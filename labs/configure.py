#!/usr/bin/env python3
"""Configuração interativa local da POC. Não cria recursos ou publica commits."""
import argparse
import configparser
import ipaddress
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile

import yaml

sys.dont_write_bytecode = True
from check_config import ROOT, origin_url, repository_references, require, validate_common

REGION = "us-east-1"
PROFILE = "platform-hub"
COMMON = Path("foundation/config/common.yaml")
TFVARS = Path("foundation/stacks/platform-hub/hub.auto.tfvars")
EXECUTOR_IAM = Path("foundation/iam/executor")


def ask(label, default=None, validate=lambda v: bool(v)):
    while True:
        suffix = f" [{default}]" if default is not None else ""
        value = input(f"{label}{suffix}: ").strip()
        if not value and default is not None:
            value = default
        if validate(value):
            return value
        print("Valor inválido. Confira o formato informado.")


def yes(label, default=False):
    return ask(label + " (s/n)", "s" if default else "n",
               lambda v: v.lower() in ("s", "n")).lower() == "s"


def aws(*args, capture=False):
    return subprocess.run(["aws", *args], cwd=ROOT, check=True, text=True,
                          stdout=subprocess.PIPE if capture else None)


def account_from_session():
    profiles = aws("configure", "list-profiles", capture=True).stdout.splitlines()
    if PROFILE not in profiles or yes("Reconfigurar o profile AWS SSO platform-hub?"):
        print("O assistente AWS solicita URL SSO, região Identity Center, conta e permission set.")
        aws("configure", "sso", "--profile", PROFILE)
    command = ("sts", "get-caller-identity", "--profile", PROFILE, "--region", REGION,
               "--query", "Account", "--output", "text", "--no-cli-pager")
    try:
        account = aws(*command, capture=True).stdout.strip()
    except subprocess.CalledProcessError:
        aws("sso", "login", "--profile", PROFILE)
        account = aws(*command, capture=True).stdout.strip()
    require(bool(re.fullmatch(r"[0-9]{12}", account)), "STS não retornou um Account ID válido.")
    print(f"Conta da plataforma descoberta por STS: {account} ({REGION})")
    return account


def local_sso_region(session):
    path = Path(os.environ.get("AWS_CONFIG_FILE", "~/.aws/config")).expanduser()
    config = configparser.ConfigParser(interpolation=None)
    config.read(path, encoding="utf-8")
    section = f"sso-session {session}"
    require(config.has_section(section) and config[section].get("sso_start_url"),
            f"Cadastre a sessão {session} com aws configure sso-session.")
    return config[section].get("sso_region", "")


def configure_profiles(common, profile=""):
    validate_common(common)
    targets = common["entities"]["entity-a"]["environments"]
    accounts = {PROFILE: common["platform"]["aws"], "entity-a-uat": targets["uat"],
                "entity-a-prod": targets["prod"]}
    require(not profile or profile in accounts, f"Profile inválido: {profile}.")
    session = common["sso"]["session"]
    require(local_sso_region(session) == common["sso"]["region"],
            f"A região da sessão SSO {session} diverge de common.yaml.")
    for name in ([profile] if profile else accounts):
        account = accounts[name]
        for field, value in (("sso_session", session), ("sso_account_id", account["accountId"]),
                             ("sso_role_name", account["permissionSet"]), ("region", account["region"])):
            aws("configure", "set", field, value, "--profile", name)
        print(f"Profile {name} configurado com a sessão {session}.")


def update_target_trust(original, account):
    trust = json.loads(original)
    statement = trust["Statement"][0]
    principal = f"arn:aws:iam::{account}:root"
    client = f"arn:aws:iam::{account}:role/TerraformClient"
    condition = statement["Condition"]["ArnEquals"]
    if statement["Principal"]["AWS"] == principal and condition["aws:PrincipalArn"] == client:
        return original
    statement["Principal"]["AWS"] = principal
    condition["aws:PrincipalArn"] = client
    return json.dumps(trust, indent=2) + "\n"


def update_client_policy(original, account):
    policy = json.loads(original)
    statement = policy["Statement"][0]
    execution = f"arn:aws:iam::{account}:role/TerraformExecution-entity-a-uat"
    if statement["Resource"] == execution:
        return original
    statement["Resource"] = execution
    return json.dumps(policy, indent=2) + "\n"


def prepare_uat_role(common):
    validate_common(common)
    target = common["entities"]["entity-a"]["environments"]["uat"]
    flags = ("--profile", "entity-a-uat", "--region", target["region"], "--output", "json", "--no-cli-pager")
    caller = json.loads(aws("sts", "get-caller-identity", *flags, capture=True).stdout)
    require(caller["Account"] == target["accountId"], "O profile entity-a-uat aponta para outra conta.")
    role_prefix = f"AWSReservedSSO_{target['permissionSet']}_"
    match = re.fullmatch(
        f"arn:aws:sts::{target['accountId']}:assumed-role/({re.escape(role_prefix)}[A-Za-z0-9]+)/[^/]+",
        caller["Arn"],
    )
    require(match is not None, "A sessão UAT não usa o permission set cadastrado.")
    admin_role = json.loads(aws("iam", "get-role", "--role-name", match[1], *flags, capture=True).stdout)
    tags = {"Project": "platform-engineering-poc", "Entity": "entity-a", "Environment": "uat",
            "PlatformAdminRoleArn": admin_role["Role"]["Arn"]}
    payload = [{"Key": key, "Value": value} for key, value in tags.items()]
    output = EXECUTOR_IAM / "uat-role-tags.local.json"
    write(ROOT / output, json.dumps(payload, indent=2) + "\n", local=True)
    print(f"Entrada preparada em {output}.")


def build_common(original, platform_account, uat_account, prod_account, sso=None, permission_sets=None):
    common = yaml.safe_load(original)
    common["platform"]["aws"]["accountId"] = platform_account
    targets = common["entities"]["entity-a"]["environments"]
    targets["uat"]["accountId"] = uat_account
    targets["prod"]["accountId"] = prod_account
    if sso is not None:
        common["sso"] = sso
        platform_set, uat_set, prod_set = permission_sets
        common["platform"]["aws"]["permissionSet"] = platform_set
        targets["uat"]["permissionSet"] = uat_set
        targets["prod"]["permissionSet"] = prod_set
    validate_common(common)
    if common == yaml.safe_load(original):
        return original
    # Preservar o comentário inicial e demais parâmetros do cadastro.
    header = "\n".join(line for line in original.splitlines() if line.startswith("#"))
    return (header + "\n" if header else "") + yaml.safe_dump(common, sort_keys=False)


def repository_changes(root, origin):
    changes = {}
    for path, field, refs in repository_references(root):
        if all(ref == origin for ref in refs):
            continue
        original = path.read_text()
        if field == "profile":
            profile = json.loads(original)
            profile["repository"] = profile["gitOpsRepository"] = origin
            updated = json.dumps(profile, indent=2, ensure_ascii=False) + "\n"
        else:
            # Alterar exclusivamente os campos identificados no contrato YAML.
            # Não tocar em chart Helm, docs históricos ou outros repositórios.
            pattern = re.compile(r"^(\s*(?:-\s*)?" + field + r":\s*)([^\r\n]+)$", re.M)
            def replace(match):
                value = yaml.safe_load(match.group(2))
                return match.group(1) + origin if value in refs else match.group(0)
            updated = pattern.sub(replace, original)
            docs = list(yaml.safe_load_all(updated))
            if field == "repoURL":
                spec = docs[0]["spec"]
                found = [src["repoURL"] for src in spec.get("sources", [spec.get("source")])
                         if src and not src.get("chart")]
            else:
                found = [doc["spec"]["sourceRef"]["repository"] for doc in docs
                         if doc and doc.get("kind") == "TerraformStack"
                         and doc.get("spec", {}).get("sourceRef", {}).get("repository")]
            require(len(found) == len(refs) and all(v == origin for v in found),
                    f"Não foi possível ajustar as referências em {path.relative_to(root)}.")
        changes[path] = updated
    return changes


def valid_cidr(value):
    if value == "":
        return True
    try:
        cidrs = [ipaddress.IPv4Network(v.strip(), strict=True) for v in value.split(",")]
        return all(network.prefixlen > 0 for network in cidrs)
    except ValueError:
        return False


def local_inputs():
    arn = ask("ARN da instância IAM Identity Center",
              validate=lambda v: bool(re.fullmatch(r"arn:aws:sso:::instance/(ssoins|ins)-[A-Za-z0-9]+", v)))
    region = ask("Região do Identity Center", REGION,
                 lambda v: bool(re.fullmatch(r"[a-z]{2}-[a-z]+-[0-9]+", v)))
    group = ask("ID do grupo ADMIN autorizado no Argo CD",
                validate=lambda v: bool(re.fullmatch(r"(?:[0-9a-fA-F]{10}-)?[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}", v)))
    cidrs = ask("CIDRs IPv4 autorizados, separados por vírgula (vazio: acesso privado)",
                "", valid_cidr)
    quote = json.dumps
    return (
        "# Arquivo local, ignorado pelo Git. Gerado por make configure.\n"
        "identity_center = {\n"
        f"  instance_arn = {quote(arn)}\n"
        f"  region = {quote(region)}\n"
        f"  groups = {{ ADMIN = [{quote(group)}] }}\n"
        "}\n"
        f"api_public_access_cidrs = {quote([v.strip() for v in cidrs.split(',') if v.strip()])}\n"
    )


def write(path, content, local=False):
    require(not path.is_symlink(), f"Recusado caminho simbólico: {path.name}")
    mode = 0o600 if local else path.stat().st_mode & 0o777
    with tempfile.NamedTemporaryFile("w", dir=path.parent, delete=False, encoding="utf-8") as stream:
        temporary = Path(stream.name)
        try:
            stream.write(content)
            stream.flush()
            os.chmod(temporary, mode)
            os.replace(temporary, path)
        finally:
            temporary.unlink(missing_ok=True)


def main():
    require(sys.stdin.isatty(), "Execute make configure em um terminal interativo.")
    origin = origin_url()
    print(f"Origem Git detectada: {origin}")
    print("Use o repositório próprio para publicar configurações de outro ambiente.")
    print("Nenhum recurso AWS será criado. O profile SSO pode ser configurado pela AWS CLI.")
    require(yes("Continuar?", True), "Configuração cancelada.")
    local_path = ROOT / TFVARS
    require(not local_path.is_symlink(), "hub.auto.tfvars não pode ser symlink.")
    ignored = subprocess.run(["git", "check-ignore", "-q", str(TFVARS)], cwd=ROOT)
    require(ignored.returncode == 0, "hub.auto.tfvars deve ser ignorado pelo Git e não rastreado.")
    common_path = ROOT / COMMON
    original = common_path.read_text()
    current = yaml.safe_load(original)
    platform = account_from_session()
    same_platform = current["platform"]["aws"]["accountId"] == platform
    targets = current["entities"]["entity-a"]["environments"]
    def destination(env, excluded):
        default = targets[env]["accountId"] if same_platform else None
        return ask(f"Account ID de {env.upper()}", default,
                   lambda v: bool(re.fullmatch(r"[0-9]{12}", v)) and v not in excluded)
    uat = destination("uat", {platform})
    prod = destination("prod", {platform, uat})
    session = aws("configure", "get", "sso_session", "--profile", PROFILE, capture=True).stdout.strip()
    sso = {"session": session, "region": local_sso_region(session)}
    hub_set = aws("configure", "get", "sso_role_name", "--profile", PROFILE, capture=True).stdout.strip()
    uat_set = ask("Permission set de UAT", targets["uat"]["permissionSet"] if same_platform else hub_set)
    prod_set = ask("Permission set de PROD", targets["prod"]["permissionSet"] if same_platform else hub_set)
    common = build_common(original, platform, uat, prod, sso, (hub_set, uat_set, prod_set))
    changes = repository_changes(ROOT, origin)
    if common != original:
        changes[common_path] = common
    for name, update, account in (
        ("uat-client-trust.json", update_target_trust, platform),
        ("target-trust.json", update_target_trust, uat),
        ("uat-client-policy.json", update_client_policy, uat),
    ):
        path = ROOT / EXECUTOR_IAM / name
        previous = path.read_text()
        updated = update(previous, account)
        if updated != previous:
            changes[path] = updated
    local = None
    if local_path.exists():
        if not same_platform:
            print("A conta mudou; revise a configuração local do Identity Center para a nova conta.")
        if yes("Manter hub.auto.tfvars existente (inclusive overrides)?", same_platform):
            print("Arquivo local preservado; o preflight verificará o conteúdo.")
        elif yes("Substituir todo hub.auto.tfvars? Overrides manuais serão perdidos."):
            local = local_inputs()
        else:
            raise ValueError("Configuração cancelada; arquivo local preservado.")
    else:
        local = local_inputs()
    print("\nArquivos versionados a atualizar:")
    for path in sorted(changes):
        print(" -", path.relative_to(ROOT))
    if not changes:
        print(" - nenhum")
    print("Arquivo local:", TFVARS, "(atualizar)" if local is not None else "(preservar)")
    print("O cadastro Git guarda contas, regiões, nome da sessão SSO e permission sets.")
    print("A URL e os tokens SSO ficam na configuração local da AWS CLI. ARN, grupo do Argo CD e CIDRs ficam no tfvars local.")
    require(yes("Gravar configurações?", True), "Configuração cancelada.")
    for path in changes:
        require(path.is_file() and not path.is_symlink(), f"Arquivo inválido: {path.relative_to(ROOT)}")
    for path, value in changes.items():
        write(path, value)
    if local is not None:
        write(local_path, local, local=True)
    print("Configuração gravada. Nenhum commit, push ou apply foi executado.")
    print("Use make profiles para configurar os profiles AWS a partir do cadastro.")
    print("Revise git diff; publique as alterações na main do seu repositório antes de make up.")
    print("Execute make preflight para validar a configuração.")


if __name__ == "__main__":
    try:
        parser = argparse.ArgumentParser(description=__doc__)
        mode = parser.add_mutually_exclusive_group()
        mode.add_argument("--profiles", metavar="PROFILE", help="Configura um profile ou todos se vazio.")
        mode.add_argument("--prepare-uat-role", action="store_true", help="Gera o JSON local de tags da role UAT.")
        args = parser.parse_args()
        if args.prepare_uat_role:
            prepare_uat_role(yaml.safe_load((ROOT / COMMON).read_text()))
        elif args.profiles is not None:
            configure_profiles(yaml.safe_load((ROOT / COMMON).read_text()), args.profiles)
        else:
            main()
    except (ValueError, KeyError, TypeError, OSError, subprocess.CalledProcessError, yaml.YAMLError,
            EOFError, KeyboardInterrupt) as exc:
        print(f"\n[ERRO] Configuração não concluída: {exc}", file=sys.stderr)
        sys.exit(1)
