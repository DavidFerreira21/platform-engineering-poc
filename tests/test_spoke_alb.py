#!/usr/bin/env python3
"""Testa os dois ALBs opcionais sem executar comandos AWS."""
import json
import os
from pathlib import Path
import subprocess
import unittest

import yaml

ROOT = Path(__file__).resolve().parents[1]
BASE = ROOT / "data-plane/contoso-bank/domains"
APPS = ROOT / "workflow-plane/argocd/management/uat/workloads"


class SpokeAlbTest(unittest.TestCase):
    def bash(self, command, **extra):
        return subprocess.run(["bash", "-c", "set -euo pipefail; source labs/spoke-apps-alb.sh; " + command],
                              cwd=ROOT, env={**os.environ, **extra}, text=True, capture_output=True)

    def test_cidrs_allow_world_only_for_the_explicit_lab_default_or_override(self):
        default = self.bash("unset SPOKE_ALB_CIDRS; spoke_alb_cidrs")
        self.assertEqual(json.loads(default.stdout), ["0.0.0.0/0"])
        public = self.bash("spoke_alb_cidrs", SPOKE_ALB_CIDRS="0.0.0.0/0")
        self.assertEqual(json.loads(public.stdout), ["0.0.0.0/0"])
        for input_value in ("", "0.0.0.0/0,8.8.8.8/32", "1.0.0.0/8", "192.168.0.1/32", "224.0.0.1/32", "127.0.0.1/32",
                            "8.8.8.8/24", "2001:4860:4860::8888/128"):
            with self.subTest(input_value=input_value):
                self.assertNotEqual(self.bash("spoke_alb_cidrs", SPOKE_ALB_CIDRS=input_value).returncode, 0)
        res = self.bash("spoke_alb_cidrs", SPOKE_ALB_CIDRS="9.9.9.9/32, 8.8.8.8/32,8.8.8.8/32")
        self.assertEqual(json.loads(res.stdout), ["8.8.8.8/32", "9.9.9.9/32"])

    def test_overlays_leave_core_private_and_match_class_permissions(self):
        for domain, tier, health in (("faturas", "pci", "/ready"), ("ping", "nonpci", "/healthz")):
            app = yaml.safe_load((APPS / f"uat-{domain}-ui.yaml").read_text())
            spec = app["spec"]
            self.assertEqual(spec["destination"], {"name": f"contoso-bank-uat-{tier}", "namespace": domain})
            self.assertEqual(spec["project"], f"{domain}-uat")
            ingress = yaml.safe_load((ROOT / spec["source"]["path"] / "ingress.yaml").read_text())
            self.assertEqual(ingress["metadata"]["annotations"]["alb.ingress.kubernetes.io/healthcheck-path"], health)
            self.assertEqual(json.loads(ingress["metadata"]["annotations"]["alb.ingress.kubernetes.io/listen-ports"]), [{"HTTPS": 443}])
            self.assertEqual(ingress["spec"]["ingressClassName"], f"{domain}-lab-ui")
            self.assertEqual(ingress["spec"]["rules"][0]["http"]["paths"][0]["backend"]["service"]["name"], domain)
            source = yaml.safe_load((APPS / f"uat-{domain}.yaml").read_text())["spec"]["source"]
            svc = yaml.safe_load((ROOT / source["path"] / "templates/service.yaml").read_text())
            self.assertEqual(svc["spec"]["type"], "ClusterIP")
            result = self.bash(f"""spoke_alb_class_manifest {domain} 'arn:aws:acm:us-east-1:111122223333:certificate/fixture'                                   '["subnet-1","subnet-2","subnet-3"]' '["8.8.8.8/32"]'""")
            params, klass = json.loads(result.stdout)["items"]
            self.assertEqual(params["spec"]["namespaceSelector"]["matchLabels"]["kubernetes.io/metadata.name"], domain)
            self.assertEqual(params["spec"]["scheme"], "internet-facing")
            self.assertEqual(params["spec"]["subnets"]["ids"], ["subnet-1", "subnet-2", "subnet-3"])
            self.assertEqual(params["spec"]["inboundCIDRs"], ["8.8.8.8/32"])
            self.assertEqual(klass["spec"]["controller"], "eks.amazonaws.com/alb")

    def test_subnets_reject_private_routes_and_wrong_tags(self):
        ids = ["subnet-00000001", "subnet-00000002", "subnet-00000003"]
        subnets = {"Subnets": [{
            "SubnetId": i, "VpcId": "vpc-00000001", "State": "available",
            "AvailabilityZone": f"us-east-1{az}", "MapPublicIpOnLaunch": False, "AvailableIpAddressCount": 80,
            "Tags": [{"Key": "Tier", "Value": "public-lb"}, {"Key": "kubernetes.io/role/elb", "Value": "1"}],
        } for i, az in zip(ids, "abc")]}
        routes = {"RouteTables": [{
            "Associations": [{"SubnetId": i, "AssociationState": {"State": "associated"}} for i in ids],
            "Routes": [{"DestinationCidrBlock": "0.0.0.0/0", "State": "active", "GatewayId": "igw-00000001"}],
        }]}
        cmd = """
        uat() {
          case "$1 $2 $3 $4" in
            'ssm get-parameter --name /platform/contoso-bank/uat/network/vpc-id') echo vpc-00000001;;
            'ssm get-parameter --name /platform/contoso-bank/uat/network/public-lb-subnet-ids') echo "$FIXTURE_IDS";;
            'ec2 describe-subnets --subnet-ids '*) echo "$FIXTURE_SUBNETS";;
            'ec2 describe-route-tables --filters '*) echo "$FIXTURE_ROUTES";;
            *) return 1;;
          esac
        }
        spoke_alb_subnets
        """
        def run():
            return self.bash(cmd, FIXTURE_IDS=",".join(ids), FIXTURE_SUBNETS=json.dumps(subnets),
                             FIXTURE_ROUTES=json.dumps(routes))
        self.assertEqual(json.loads(run().stdout), ids)
        association = routes["RouteTables"][0]["Associations"].pop()
        self.assertNotEqual(run().returncode, 0)
        routes["RouteTables"][0]["Associations"].append(association)
        subnets["Subnets"][0]["Tags"][0]["Value"] = "private"
        self.assertNotEqual(run().returncode, 0)



class PublicGatewayTest(unittest.TestCase):
    def render(self, target, cidr):
        return subprocess.run(
            ["python3", "labs/render-public-gateway.py", target,
             "--certificate-arn", "arn:aws:acm:us-east-1:111122223333:certificate/12345678-1234-1234-1234-123456789abc",
             "--subnet", "subnet-00000001", "--subnet", "subnet-00000002", "--cidr", cidr],
            cwd=ROOT, text=True, capture_output=True,
        )

    def test_three_gateways_preserve_backend_and_exposure(self):
        for target, service, port, protocol, health in (
            ("argo-workflows", "argo-workflows-server", 2746, "HTTPS", "/"),
            ("faturas", "faturas", 80, "HTTP", "/ready"),
            ("ping", "ping", 80, "HTTP", "/healthz"),
        ):
            with self.subTest(target=target):
                result = self.render(target, "8.8.8.8/32")
                self.assertEqual(result.returncode, 0, result.stderr)
                group, alb, gateway, route = json.loads(result.stdout)["items"]
                self.assertEqual([x["metadata"]["namespace"] for x in (group, alb, gateway, route)], [target] * 4)
                self.assertEqual(alb["spec"]["scheme"], "internet-facing")
                self.assertEqual(alb["spec"]["sourceRanges"], ["8.8.8.8/32"])
                self.assertEqual(alb["spec"]["listenerConfigurations"][0]["protocolPort"], "HTTPS:443")
                self.assertEqual(group["spec"]["defaultConfiguration"]["protocol"], protocol)
                self.assertEqual(group["spec"]["defaultConfiguration"]["healthCheckConfig"]["healthCheckPath"], health)
                self.assertEqual(gateway["spec"]["gatewayClassName"], "eks-auto-alb")
                self.assertEqual(gateway["spec"]["listeners"], [{
                    "name": "https", "protocol": "HTTPS", "port": 443,
                    "tls": {"mode": "Terminate", "options": {
                        "gateway.k8s.aws/certificate-arn": alb["spec"]["listenerConfigurations"][0]["defaultCertificate"],
                    }},
                    "allowedRoutes": {"namespaces": {"from": "Same"}},
                }])
                self.assertEqual(route["spec"]["rules"], [{"backendRefs": [{"name": service, "port": port}]}])

    def test_hub_gateway_keeps_gitops_and_public_https_contract(self):
        app = (ROOT / "workflow-plane/argocd/hub/catalog/argo-workflows/argo-workflows-gateway-ui.yaml").read_text()
        config = (ROOT / "workflow-plane/argo-workflows/gateway/gateway.yaml").read_text()
        self.assertIn("selfHeal: true", app)
        self.assertIn("path: workflow-plane/argo-workflows/gateway", app)
        self.assertIn("/spec/listeners/0/tls/options/gateway.k8s.aws~1certificate-arn", app)
        self.assertIn("sourceRanges: [0.0.0.0/0]", config)
        self.assertNotIn("loadBalancerSubnets", config)
        self.assertIn("gateway.k8s.aws/certificate-arn: CERTIFICATE_ARN", config)
        self.assertIn("protocol: HTTPS", config)
        self.assertIn("name: argo-workflows-server\n          port: 2746", config)

    def test_default_argo_ui_uses_gateway_and_protects_legacy(self):
        result = subprocess.run(["python3", "labs/run_steps.py", "--show", "argo-ui"],
                                cwd=ROOT, capture_output=True, text=True, check=True)
        script = result.stdout
        self.assertLess(script.index("ARGO_UI_MIGRATION"), script.index("update-cluster-config"))
        self.assertIn("workflow-plane/argocd/hub/catalog/argo-workflows/argo-workflows-gateway-ui.yaml", script)
        self.assertIn("application/argo-workflows-gateway-ui --timeout=3m", script)
        self.assertIn("wait --for=condition=Programmed gateway/", script)
        self.assertIn("--pinnedpubkey", script)
        self.assertNotIn("delete application", script)
        self.assertNotIn("argo-workflows-ui.yaml", script)

    def test_make_all_keeps_publication_order_and_demo_apps_opt_in(self):
        result = subprocess.run(["make", "-n", "all"], cwd=ROOT, capture_output=True, text=True, check=True)
        commands = result.stdout
        hub = commands.index("labs/run_steps.py 01 02 03 04")
        argo_ui = commands.index("labs/run_steps.py argo-ui")
        uat = commands.index("labs/run_steps.py 13 14 15 16 17")
        self.assertLess(hub, argo_ui)
        self.assertLess(argo_ui, uat)
        self.assertNotIn("labs/run_steps.py apps-ui", commands)

    def test_custom_admin_input_requires_cidr_restriction(self):
        self.assertNotEqual(self.render("argo-workflows", "0.0.0.0/0").returncode, 0)
        self.assertNotEqual(self.render("management", "8.8.8.8/32").returncode, 0)
        self.assertEqual(self.render("ping", "0.0.0.0/0").returncode, 0)


if __name__ == "__main__":
    unittest.main()
