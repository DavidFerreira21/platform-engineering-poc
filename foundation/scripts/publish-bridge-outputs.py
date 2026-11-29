"""Publica os outputs permitidos após a verificação da stack pelo Workflow."""
import argparse
import json
import re
import subprocess
import sys


def aws(region, *args):
    return subprocess.check_output(["aws", "--region", region, *args], text=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("entity", "environment", "region", "account-id"):
        parser.add_argument("--" + name, required=True)
    parser.add_argument("--stack", required=True, choices=("network", "eks"))
    args = parser.parse_args()
    if not all(re.fullmatch(r"[a-z0-9][a-z0-9-]*", part)
               for part in (args.entity, args.environment)):
        parser.error("Entity ou Environment inválido.")
    values = json.load(sys.stdin)
    allowed = r"network/(vpc-id|(web|database)-(nonpci|pci)-subnet-ids)|eks/(hub|management|nonpci|pci)/cluster-(name|endpoint)"
    if not isinstance(values, dict) or any(
        not re.fullmatch(allowed, key) or not isinstance(value, str) or not value
        for key, value in values.items()
    ):
        parser.error("Output fora do contrato do Bridge.")
    if not values:
        return
    if any(not key.startswith(args.stack + "/") for key in values):
        parser.error("Output pertence a outra stack.")
    if args.stack == "network":
        required = {"network/vpc-id"} | {f"network/{group}-subnet-ids" for group in
            ("web-nonpci", "web-pci", "database-nonpci", "database-pci")}
        if set(values) != required or not re.fullmatch(r"vpc-[0-9a-f]+", values["network/vpc-id"]):
            parser.error("Contrato Network incompleto ou VPC inválida.")
        subnets = [item for key, value in values.items() if key.endswith("-subnet-ids") for item in value.split(",")]
        if len(subnets) != 12 or len(set(subnets)) != 12 or not all(re.fullmatch(r"subnet-[0-9a-f]+", item) for item in subnets) or any(len(value.split(",")) != 3 for key, value in values.items() if key.endswith("-subnet-ids")):
            parser.error("Subnets do Bridge inválidas.")
    else:
        for key, value in values.items():
            profile = key.split("/")[1]
            prefix = f"eks/{profile}/"
            if profile not in ("management", "nonpci", "pci") or not {prefix + "cluster-name", prefix + "cluster-endpoint"} <= set(values):
                parser.error("Contrato EKS incompleto.")
            if key.endswith("cluster-name") and value != f"{args.entity}-{args.environment}-{profile}":
                parser.error("Nome de cluster inesperado.")
            if key.endswith("cluster-endpoint") and not re.fullmatch(r"https://[A-Za-z0-9.-]+", value):
                parser.error("Endpoint inválido.")
    account = aws(args.region, "sts", "get-caller-identity", "--query", "Account", "--output", "text").strip()
    if account != args.account_id:
        parser.error("Identidade do publicador fora da conta esperada.")
    for key, value in sorted(values.items()):
        path = f"/platform/{args.entity}/{args.environment}/{key}"
        aws(args.region, "ssm", "put-parameter", "--name", path, "--type", "String",
            "--value", value, "--overwrite")


if __name__ == "__main__":
    main()
