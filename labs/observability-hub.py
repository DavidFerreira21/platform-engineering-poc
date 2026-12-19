#!/usr/bin/env python3
"""Entrega explícita das credenciais de leitura e da configuração do Grafana."""
import argparse
import copy
import base64
import json
import re
import subprocess
import time
import urllib.error
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def run(command, payload=None):
    result = subprocess.run(command, input=payload, text=True, capture_output=True)
    if result.returncode:
        # As saídas podem conter detalhes de kubeconfig ou material sensível.
        raise SystemExit(f"Falhou: {command[0]} {command[1]} (exit {result.returncode}).")
    return result.stdout


def aws(args, service, *operation):
    return json.loads(run([
        "aws", "--profile", args.profile, "--region", args.region,
        "--no-cli-pager", "--output", "json", service, *operation,
    ]) or "{}")


def connection_secret(args):
    reader = copy.copy(args)
    if getattr(args, "secret_profile", None):
        reader.profile = args.secret_profile
    arn = args.secret_arn.split(":", 5)
    if len(arn) != 6 or arn[:3] != ["arn", "aws", "secretsmanager"] or arn[3] != args.region:
        raise SystemExit("Informe o ARN completo do segredo na região do lab.")
    if aws(reader, "sts", "get-caller-identity")["Account"] != arn[4]:
        raise SystemExit("Use um perfil da conta que mantém o segredo de leitura.")
    response = aws(reader, "secretsmanager", "get-secret-value", "--secret-id", args.secret_arn)
    secret = json.loads(response["SecretString"])
    username, password = secret["username"], secret["password"]
    if not re.fullmatch(r"[a-zA-Z0-9_-]{1,64}", username):
        raise SystemExit("Username de leitura inválido.")
    if not re.fullmatch(r"[ -~]{24,72}", password):
        raise SystemExit("Use uma senha aleatória de 24 a 72 caracteres ASCII imprimíveis.")
    return username, password


def proxy_secret(args, username, password):
    server = aws(args, "eks", "describe-cluster", "--name", args.cluster)["cluster"]["endpoint"]
    prefix = ["kubectl", "--context", args.context]
    kubeconfig = json.loads(run(prefix + ["config", "view", "--minify", "-o", "json"]))
    if kubeconfig["clusters"][0]["cluster"]["server"] != server:
        raise SystemExit("O contexto kubectl não aponta para o cluster Management verificado.")
    hashed = run(["htpasswd", "-niB", username], password + "\n").strip()
    manifest = {
        "apiVersion": "v1",
        "kind": "Secret",
        "metadata": {"namespace": "observability", "name": "observability-read-auth"},
        "type": "Opaque",
        "data": {"htpasswd": base64.b64encode((hashed + "\n").encode()).decode()},
    }
    run(prefix + [
        "apply", "--server-side", "--field-manager=poc-observability-read",
        "-f", "-",
    ], json.dumps(manifest))
    print("Credencial de leitura sincronizada no Management.")


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


def grafana_api(endpoint, token, method, path, body=None, missing=False):
    request = urllib.request.Request(
        endpoint + path, json.dumps(body).encode() if body is not None else None,
        {"Authorization": "Bearer " + token, "Content-Type": "application/json"}, method=method,
    )
    try:
        with urllib.request.build_opener(NoRedirect()).open(request, timeout=20) as response:
            return json.load(response)
    except urllib.error.HTTPError as exc:
        if missing and exc.code == 404:
            return None
        raise SystemExit(f"Grafana {method} {path}: HTTP {exc.code}") from None


def save_datasource(endpoint, token, datasource):
    path = "/api/datasources/uid/" + datasource["uid"]
    if grafana_api(endpoint, token, "GET", path, missing=True) is None:
        grafana_api(endpoint, token, "POST", "/api/datasources", datasource)
    else:
        grafana_api(endpoint, token, "PUT", path, datasource)


def configure_grafana(args, username, password):
    ws = aws(args, "grafana", "describe-workspace", "--workspace-id", args.workspace)["workspace"]
    endpoint = "https://" + ws["endpoint"]
    if not re.fullmatch(r"https://[a-z0-9-]+\.grafana-workspace\.[a-z0-9-]+\.amazonaws\.com", endpoint):
        raise SystemExit("Endpoint de Managed Grafana não reconhecido.")
    workspace = ["--workspace-id", args.workspace]
    service = aws(args, "grafana", "create-workspace-service-account", *workspace,
                  "--name", "poc-bootstrap-" + str(time.time_ns()), "--grafana-role", "ADMIN")
    service_flags = workspace + ["--service-account-id", service["id"]]
    try:
        token = aws(args, "grafana", "create-workspace-service-account-token", *service_flags,
                    "--name", "provisionamento", "--seconds-to-live", "300")["serviceAccountToken"]
        try:
            if args.mode == "amp":
                save_datasource(endpoint, token["key"], {
                    "uid": "uat-amp", "name": "AMP | UAT", "type": "grafana-amazonprometheus-datasource",
                    "access": "proxy",
                    "url": f"https://aps-workspaces.{args.region}.amazonaws.com/workspaces/{args.amp_id}",
                    "jsonData": {
                        "authType": "default", "defaultRegion": args.region,
                        "assumeRoleArn": args.amp_role, "sigV4Auth": True, "sigV4Region": args.region,
                        "sigV4AuthType": "default", "sigV4AssumeRoleArn": args.amp_role,
                    },
                })
                return

            for uid, label, kind in (("uat-loki", "Loki", "loki"), ("uat-tempo", "Tempo", "tempo")):
                datasource = {
                    "uid": uid, "name": label + " | UAT", "type": kind,
                    "access": "proxy", "url": "https://" + args.hostname,
                    "basicAuth": True, "basicAuthUser": username,
                    "jsonData": {"httpMethod": "GET", "tlsSkipVerify": False},
                    "secureJsonData": {"basicAuthPassword": password},
                }
                if args.ca:
                    datasource["jsonData"]["tlsAuthWithCACert"] = True
                    datasource["secureJsonData"]["tlsCACert"] = args.ca.read_text()
                save_datasource(endpoint, token["key"], datasource)

            for asset in ("ping.json", "faturas.json"):
                dashboard = json.loads((ROOT / "observability-plane/hub/dashboards" / asset).read_text())
                saved = grafana_api(endpoint, token["key"], "POST", "/api/dashboards/db",
                                    {"dashboard": dashboard, "overwrite": True})
                print(endpoint + saved["url"])
        finally:
            aws(args, "grafana", "delete-workspace-service-account-token", *service_flags,
                "--token-id", token["id"])
    finally:
        aws(args, "grafana", "delete-workspace-service-account", *service_flags)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--profile", required=True)
    parser.add_argument("--account", required=True)
    parser.add_argument("--region", required=True)
    subcommands = parser.add_subparsers(dest="mode", required=True)
    proxy = subcommands.add_parser("proxy")
    proxy.add_argument("--cluster", required=True)
    proxy.add_argument("--context", required=True)
    proxy.add_argument("--secret-arn", required=True)
    amp = subcommands.add_parser("amp")
    amp.add_argument("--workspace", required=True)
    amp.add_argument("--amp-id", required=True)
    amp.add_argument("--amp-role", required=True)
    grafana = subcommands.add_parser("grafana")
    grafana.add_argument("--workspace", required=True)
    grafana.add_argument("--hostname", required=True)
    grafana.add_argument("--secret-arn", required=True)
    grafana.add_argument("--secret-profile", required=True)
    grafana.add_argument("--ca", type=Path)
    args = parser.parse_args()

    if aws(args, "sts", "get-caller-identity")["Account"] != args.account:
        raise SystemExit("Conta AWS diferente da autorizada para o lab.")
    if args.mode == "amp":
        configure_grafana(args, None, None)
        print("Datasource AMP configurado.")
    else:
        username, password = connection_secret(args)
        if args.mode == "proxy":
            proxy_secret(args, username, password)
        else:
            if not re.fullmatch(r"[a-z0-9.-]+", args.hostname):
                raise SystemExit("Hostname de leitura inválido.")
            configure_grafana(args, username, password)


if __name__ == "__main__":
    main()
