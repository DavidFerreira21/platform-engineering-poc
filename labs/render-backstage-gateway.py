#!/usr/bin/env python3
"""Render the Backstage service and its route on the existing Hub Gateway."""
import argparse
import json
import re

APP = "backstage"
ARGO = "argo-workflows"
GATEWAY = "argo-workflows-gateway-ui"
API = "gateway.networking.k8s.io"
HEALTH = "/.backstage/health/v1/readiness"
SECRET_KEYS = (
    ("BACKSTAGE_GITHUB_CLIENT_ID", "github-client-id"),
    ("BACKSTAGE_GITHUB_CLIENT_SECRET", "github-client-secret"),
    ("BACKSTAGE_BACKEND_SECRET", "backend-secret"),
    ("BACKSTAGE_GITHUB_USER_ID", "github-user-id"),
    ("BACKSTAGE_GITHUB_USER_NAME", "github-user-name"),
)


def item(api, kind, namespace, *, name=APP, **fields):
    return {
        "apiVersion": api, "kind": kind,
        "metadata": {"name": name, "namespace": namespace}, **fields,
    }


def render(host, image, pull_secret=None):
    labels = {"app.kubernetes.io/name": APP}
    return {"apiVersion": "v1", "kind": "List", "items": [
        item("apps/v1", "Deployment", APP, spec={
            "replicas": 1,
            "strategy": {"type": "Recreate"},
            "selector": {"matchLabels": labels},
            "template": {"metadata": {"labels": labels}, "spec": {
                "automountServiceAccountToken": False,
                **({"imagePullSecrets": [{"name": pull_secret}]} if pull_secret else {}),
                "securityContext": {"runAsNonRoot": True, "runAsUser": 1000,
                                    "runAsGroup": 1000, "fsGroup": 1000,
                                    "seccompProfile": {"type": "RuntimeDefault"}},
                "containers": [{
                    "name": APP, "image": image, "ports": [{"name": "http", "containerPort": 7007}],
                    "securityContext": {"allowPrivilegeEscalation": False,
                                        "capabilities": {"drop": ["ALL"]}},
                    "env": [{"name": "BACKSTAGE_PUBLIC_URL", "value": f"https://{host}"}] + [
                        {"name": env, "valueFrom": {"secretKeyRef": {"name": "backstage-oauth", "key": key}}}
                        for env, key in SECRET_KEYS
                    ],
                    "volumeMounts": [{"name": "data", "mountPath": "/var/lib/backstage"}],
                    "readinessProbe": {"httpGet": {"path": HEALTH, "port": "http"}, "timeoutSeconds": 2},
                    "resources": {"requests": {"cpu": "200m", "memory": "384Mi"},
                                  "limits": {"memory": "1Gi"}},
                }],
                "volumes": [{"name": "data", "emptyDir": {"sizeLimit": "512Mi"}}],
            }},
        }),
        item("v1", "Service", APP, spec={
            "type": "ClusterIP", "selector": labels,
            "ports": [{"name": "http", "port": 7007, "targetPort": "http"}],
        }),
        item("gateway.k8s.aws/v1", "TargetGroupConfiguration", APP, spec={
            "targetReference": {"kind": "Service", "name": APP},
            "defaultConfiguration": {
                "targetType": "ip", "protocol": "HTTP",
                "healthCheckConfig": {"healthCheckPath": HEALTH, "healthCheckProtocol": "HTTP",
                                      "matcher": {"httpCode": "200"}},
            },
        }),
        item(f"{API}/v1beta1", "ReferenceGrant", APP, spec={
            "from": [{"group": API, "kind": "HTTPRoute", "namespace": ARGO}],
            "to": [{"group": "", "kind": "Service", "name": APP}],
        }),
        # This keeps the listener's Same namespace policy and the catch-all Argo route intact.
        item(f"{API}/v1", "HTTPRoute", ARGO, spec={
            "hostnames": [host],
            "parentRefs": [{"name": GATEWAY, "sectionName": "https"}],
            "rules": [{"backendRefs": [{"name": APP, "namespace": APP, "port": 7007}]}],
        }),
    ]}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--host", required=True)
    parser.add_argument("--image", required=True)
    parser.add_argument("--pull-secret", help="Secret de leitura do registro, se a imagem for privada")
    args = parser.parse_args()
    labels = args.host.split(".")
    if (len(args.host) > 253 or len(labels) < 2 or
            not all(re.fullmatch(r"[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?", x) for x in labels)
            or labels[-1] in {"lab", "local", "localhost", "internal"}
            or not re.search(r"[a-z]", labels[-1]) or args.host.endswith(".elb.amazonaws.com")):
        parser.error("informe um hostname DNS dedicado e coberto pelo ACM, sem esquema ou path")
    if not re.fullmatch(r"(?:[a-z0-9.-]+(?::[0-9]+)?/)(?:[a-z0-9._-]+/)*[a-z0-9._-]+@sha256:[a-f0-9]{64}", args.image):
        parser.error("informe a imagem do portal com registro explícito e digest sha256")
    if args.pull_secret and not re.fullmatch(r"[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?", args.pull_secret):
        parser.error("informe somente o nome DNS do Secret")
    print(json.dumps(render(args.host, args.image, args.pull_secret), indent=2))


if __name__ == "__main__":
    main()
