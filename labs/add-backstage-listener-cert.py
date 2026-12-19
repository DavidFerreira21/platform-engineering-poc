#!/usr/bin/env python3
"""Add the Backstage SNI certificate to the existing Argo CD Gateway Application."""
import argparse
import re
import sys

import yaml


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("certificate")
    args = parser.parse_args()
    if not re.fullmatch(r"arn:aws:acm:[a-z0-9-]+:[0-9]{12}:certificate/[a-f0-9-]{36}", args.certificate):
        parser.error("informe um ARN ACM válido")
    app = yaml.safe_load(sys.stdin)
    if app["kind"] != "Application" or app["metadata"]["name"] != "argo-workflows-gateway-ui":
        parser.error("esperava somente a Application do Gateway do Argo Workflows")
    patches = app["spec"]["source"]["kustomize"]["patches"]
    patch = next(p for p in patches if p["target"]["kind"] == "LoadBalancerConfiguration")
    ops = yaml.safe_load(patch["patch"])
    if not any(x.get("path") == "/spec/listenerConfigurations/0/defaultCertificate" for x in ops):
        parser.error("não foi possível identificar o listener HTTPS do Argo Workflows")
    ops.append({"op": "add", "path": "/spec/listenerConfigurations/0/certificates",
                "value": [args.certificate]})
    patch["patch"] = yaml.safe_dump(ops, sort_keys=False)
    print(yaml.safe_dump(app, sort_keys=False), end="")


if __name__ == "__main__":
    main()
