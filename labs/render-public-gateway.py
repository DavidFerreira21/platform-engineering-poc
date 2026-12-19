#!/usr/bin/env python3
"""Renderiza a entrada pública opcional de um serviço. Não chama AWS ou kubectl."""

import argparse
import ipaddress
import json
import re

AWS_GATEWAY = "gateway.k8s.aws/v1"
GATEWAY_API = "gateway.networking.k8s.io/v1"
# namespace, Service, porta, protocolo até o pod, caminho de saúde
BACKENDS = {
    "argo-workflows": ("argo-workflows", "argo-workflows-server", 2746, "HTTPS", "/"),
    "faturas": ("faturas", "faturas", 80, "HTTP", "/ready"),
    "ping": ("ping", "ping", 80, "HTTP", "/healthz"),
}


def manifest(target, certificate, subnets, cidrs):
    namespace, service, port, backend_protocol, health = BACKENDS[target]
    name = f"{target}-gateway-ui"
    metadata = {"name": name, "namespace": namespace}

    target_group = {
        "apiVersion": AWS_GATEWAY, "kind": "TargetGroupConfiguration", "metadata": metadata,
        "spec": {"defaultConfiguration": {
            "targetType": "ip", "protocol": backend_protocol,
            "healthCheckConfig": {
                "healthCheckPath": health, "healthCheckProtocol": backend_protocol,
                "matcher": {"httpCode": "200"},
            },
        }},
    }
    load_balancer = {
        "apiVersion": AWS_GATEWAY, "kind": "LoadBalancerConfiguration", "metadata": metadata,
        "spec": {
            "scheme": "internet-facing", "ipAddressType": "ipv4", "sourceRanges": cidrs,
            "defaultTargetGroupConfiguration": {"name": name},
            "listenerConfigurations": [{
                "protocolPort": "HTTPS:443", "defaultCertificate": certificate,
                "sslPolicy": "ELBSecurityPolicy-TLS13-1-2-2021-06",
            }],
        },
    }
    if subnets:
        load_balancer["spec"]["loadBalancerSubnets"] = [{"identifier": subnet} for subnet in subnets]
    gateway = {
        "apiVersion": GATEWAY_API, "kind": "Gateway", "metadata": metadata,
        "spec": {
            "gatewayClassName": "eks-auto-alb",
            "infrastructure": {"parametersRef": {
                "group": "gateway.k8s.aws", "kind": "LoadBalancerConfiguration", "name": name,
            }},
            "listeners": [{
                "name": "https", "protocol": "HTTPS", "port": 443,
                "tls": {"mode": "Terminate", "options": {"gateway.k8s.aws/certificate-arn": certificate}},
                "allowedRoutes": {"namespaces": {"from": "Same"}},
            }],
        },
    }
    route = {
        "apiVersion": GATEWAY_API, "kind": "HTTPRoute", "metadata": metadata,
        "spec": {
            "parentRefs": [{"name": name, "sectionName": "https"}],
            "rules": [{"backendRefs": [{"name": service, "port": port}]}],
        },
    }
    return {"apiVersion": "v1", "kind": "List", "items": [target_group, load_balancer, gateway, route]}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("target", choices=BACKENDS)
    parser.add_argument("--certificate-arn", required=True)
    parser.add_argument("--subnet", action="append", default=[])
    parser.add_argument("--cidr", action="append", required=True)
    parser.add_argument("--hub-defaults", action="store_true", help="Usa as sub-redes públicas tagueadas do Hub e preserva o acesso público ao login")
    args = parser.parse_args()

    if not re.fullmatch(r"arn:aws:acm:us-east-1:\d{12}:certificate/[a-f0-9-]{36}", args.certificate_arn):
        parser.error("informe um ARN ACM válido, na região us-east-1")
    if args.hub_defaults:
        if args.target != "argo-workflows" or args.subnet or args.cidr:
            parser.error("--hub-defaults é exclusivo do Argo Workflows, sem --subnet ou --cidr")
        print(json.dumps(manifest(args.target, args.certificate_arn, [], ["0.0.0.0/0"]), indent=2))
        return
    if not 2 <= len(set(args.subnet)) == len(args.subnet) <= 3 or not all(
        re.fullmatch(r"subnet-[a-f0-9]{8}([a-f0-9]{9})?", subnet) for subnet in args.subnet
    ):
        parser.error("informe 2 ou 3 sub-redes públicas distintas")
    try:
        cidrs = list(dict.fromkeys(ipaddress.IPv4Network(value) for value in args.cidr))
    except ValueError as error:
        parser.error(str(error))
    if not 1 <= len(cidrs) <= 10 or any(
        network.prefixlen < 24 or not network.is_global or network.is_multicast
        for network in cidrs
    ):
        if not (args.target != "argo-workflows" and list(map(str, cidrs)) == ["0.0.0.0/0"]):
            parser.error("use até 10 CIDRs IPv4 públicos /24–/32, ou 0.0.0.0/0 só para uma demonstração")
    print(json.dumps(manifest(args.target, args.certificate_arn, args.subnet, list(map(str, cidrs))), indent=2))


if __name__ == "__main__":
    main()
