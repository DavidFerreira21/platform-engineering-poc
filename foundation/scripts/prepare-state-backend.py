#!/usr/bin/env python3
"""Prepara um bucket S3 dedicado a state. Por padrão, apenas confere a conta e exibe o plano."""
import argparse
import json
import re
import subprocess
import sys


class AwsError(RuntimeError):
    def __init__(self, operation, response):
        super().__init__(f"{operation} falhou (exit {response.returncode}): {response.stderr[:300]}")
        match = re.search(r"An error occurred \(([^)]+)\)", response.stderr)
        self.code = match.group(1) if match else None


def aws(profile, region, *args, json_output=False):
    cmd = ["aws", "--no-cli-pager", "--profile", profile, "--region", region, *args]
    p = subprocess.run(cmd, text=True, capture_output=True)
    if p.returncode:
        raise AwsError(" ".join(args[:2]), p)
    return json.loads(p.stdout) if json_output else p.stdout.strip()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--profile", default="platform-hub")
    parser.add_argument("--account", required=True)
    parser.add_argument("--region", required=True)
    parser.add_argument("--bucket", required=True)
    parser.add_argument("--execute", action="store_true", help="Autoriza criar/configurar bucket; sem flag somente exibe o plano")
    args = parser.parse_args()
    if not re.fullmatch(r"\d{12}", args.account):
        parser.error("Account ID precisa ter 12 dígitos")
    if not re.fullmatch(r"[a-z]{2}-[a-z0-9-]+-[0-9]", args.region):
        parser.error("Região inválida")
    if not re.fullmatch(r"[a-z0-9][a-z0-9.-]{3,61}[a-z0-9]", args.bucket):
        parser.error("Bucket S3 inválido")
    if args.bucket.startswith("xn--") or ".." in args.bucket:
        parser.error("Bucket inválido")

    identity = aws(args.profile, args.region, "sts", "get-caller-identity", json_output=True)
    if identity["Account"] != args.account:
        raise RuntimeError("Conta autenticada não corresponde à conta autorizada")
    if not args.execute:
        print("PREVIEW: preparar S3 com acesso público bloqueado, versionamento, criptografia e HTTPS obrigatório.")
        print(f"Account={args.account} Region={args.region} Bucket={args.bucket}")
        print("Nenhum recurso criado. Para autorizar, acrescente --execute.")
        return

    def bucket_call(operation, *extra, json_output=False):
        return aws(args.profile, args.region, "s3api", operation, "--bucket", args.bucket,
                   "--expected-bucket-owner", args.account, *extra, json_output=json_output)

    try:
        bucket_call("head-bucket")
    except AwsError as error:
        if error.code not in {"404", "NotFound", "NoSuchBucket"}:
            raise
        call = ["s3api", "create-bucket", "--bucket", args.bucket,
                "--object-ownership", "BucketOwnerEnforced"]
        if args.region != "us-east-1":
            call += ["--create-bucket-configuration", f"LocationConstraint={args.region}"]
        aws(args.profile, args.region, *call)

    location = bucket_call("get-bucket-location", "--query", "LocationConstraint", "--output", "text")
    location = {"None": "us-east-1", "null": "us-east-1", "": "us-east-1", "EU": "eu-west-1"}.get(location, location)
    if location != args.region:
        raise RuntimeError("Bucket em região diferente da autorizada")

    partition = identity["Arn"].split(":")[1]
    bucket_arn = f"arn:{partition}:s3:::{args.bucket}"
    tls_statement = {
        "Sid": "DenyInsecureTransport",
        "Effect": "Deny",
        "Principal": "*",
        "Action": "s3:*",
        "Resource": [bucket_arn, f"{bucket_arn}/*"],
        "Condition": {"Bool": {"aws:SecureTransport": "false"}},
    }
    try:
        policy = json.loads(bucket_call("get-bucket-policy", "--query", "Policy", "--output", "text"))
    except AwsError as error:
        if error.code != "NoSuchBucketPolicy":
            raise
        policy = {"Version": "2012-10-17", "Statement": []}
    statements = policy["Statement"]
    if isinstance(statements, dict):
        statements = [statements]
    existing = next((s for s in statements if s.get("Sid") == tls_statement["Sid"]), None)
    if existing:
        comparable = dict(existing)
        if comparable.get("Principal") in ({"AWS": "*"}, {"AWS": ["*"]}):
            comparable["Principal"] = "*"
        comparable["Resource"] = sorted(comparable["Resource"])
        if comparable != tls_statement:
            raise RuntimeError("A regra HTTPS existente difere do baseline. Revisar a política antes de continuar.")

    ownership = bucket_call("get-bucket-ownership-controls", json_output=True)
    rules = ownership.get("OwnershipControls", {}).get("Rules", [])
    if rules != [{"ObjectOwnership": "BucketOwnerEnforced"}]:
        raise RuntimeError("O bucket de state precisa usar BucketOwnerEnforced.")

    bucket_call("put-public-access-block", "--public-access-block-configuration",
                "BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true")
    bucket_call("put-bucket-versioning", "--versioning-configuration", "Status=Enabled")
    try:
        bucket_call("get-bucket-encryption")
    except AwsError as error:
        if error.code != "ServerSideEncryptionConfigurationNotFoundError":
            raise
        bucket_call("put-bucket-encryption", "--server-side-encryption-configuration",
                    '{"Rules":[{"ApplyServerSideEncryptionByDefault":{"SSEAlgorithm":"AES256"}}]}')
    if not existing:
        policy["Statement"] = [*statements, tls_statement]
        bucket_call("put-bucket-policy", "--policy", json.dumps(policy))
    print(f"OK: state bucket protegido: {args.bucket} ({args.account}/{args.region})")
    print("NÃO excluir o bucket na limpeza do laboratório: estados e histórico são duráveis.")


if __name__ == "__main__":
    try:
        main()
    except (RuntimeError, ValueError) as error:
        print(f"ERRO: {error}", file=sys.stderr)
        raise SystemExit(1)
