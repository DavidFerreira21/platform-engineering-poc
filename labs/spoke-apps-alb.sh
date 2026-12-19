# Fonte: labs/apoio/spoke-apps-alb.md. Exige uat.sh e workload-private.sh.
spoke_alb_cidrs() {
  python3 - "${SPOKE_ALB_CIDRS-0.0.0.0/0}" <<'PY'
import ipaddress
import json
import sys

try:
    nets = [ipaddress.IPv4Network(token.strip()) for token in sys.argv[1].split(",")]
    if nets == [ipaddress.IPv4Network("0.0.0.0/0")]:
        print(json.dumps(["0.0.0.0/0"]))
        sys.exit(0)
    if not 1 <= len(nets) <= 10 or any(
        net.prefixlen < 24 or not net.is_global or net.is_multicast or net.is_reserved
        for net in nets
    ):
        raise ValueError("use 0.0.0.0/0 sozinho ou de 1 a 10 CIDRs IPv4 públicos de /24 a /32")
except ValueError as error:
    sys.exit(f"Configure SPOKE_ALB_CIDRS explicitamente: {error}")
print(json.dumps(sorted({str(net) for net in nets})))
PY
}

spoke_alb_subnets() {
  local ids vpc inventory route_tables
  local -a subnet_ids
  vpc="$(uat ssm get-parameter --name /platform/contoso-bank/uat/network/vpc-id \
    --query Parameter.Value --output text)" || return
  ids="$(uat ssm get-parameter --name /platform/contoso-bank/uat/network/public-lb-subnet-ids \
    --query Parameter.Value --output text)" || return
  [[ "$vpc" =~ ^vpc-[a-f0-9]{8}([a-f0-9]{9})?$ && "$ids" =~ ^subnet-[a-f0-9]+,subnet-[a-f0-9]+,subnet-[a-f0-9]+$ ]] || {
    echo 'SSM não contém exatamente três IDs de sub-redes ALB e uma VPC válidos.' >&2
    return 1
  }
  IFS=, read -r -a subnet_ids <<< "$ids"
  inventory="$(uat ec2 describe-subnets --subnet-ids "${subnet_ids[@]}" --output json)" || return
  jq -ce --arg vpc "$vpc" --arg ids "$ids" '
    .Subnets
    | select(length == 3 and ([.[].AvailabilityZone] | unique | length == 3)
      and ([.[].SubnetId] | sort) == ($ids | split(",") | sort))
    | select(all(.[];
        .VpcId==$vpc and .State=="available" and .MapPublicIpOnLaunch==false
        and .AvailableIpAddressCount>=8
        and any(.Tags[]; .Key=="Tier" and .Value=="public-lb")
        and any(.Tags[]; .Key=="kubernetes.io/role/elb" and .Value=="1")))
    | [.[].SubnetId] | sort
  ' <<< "$inventory" >/dev/null || return
  route_tables="$(uat ec2 describe-route-tables --filters "Name=vpc-id,Values=$vpc" --output json)" || return
  jq -cer --arg ids "$ids" '
    .RouteTables as $tables | ($ids | split(",") | sort)
    | select(all(.[]; . as $id | any($tables[];
        any(.Associations[]?; .SubnetId==$id and .AssociationState.State=="associated")
        and any(.Routes[]; .DestinationCidrBlock=="0.0.0.0/0" and .State=="active"
             and ((.GatewayId // "") | startswith("igw-"))))))
  ' <<< "$route_tables"
}

spoke_alb_certificate() (
  set -euo pipefail
  local arn="${SPOKE_ALB_CERT_ARN:-}" temporary
  if [[ -z "$arn" ]]; then
    arn="$(uat acm list-certificates --certificate-statuses ISSUED \
      --query "CertificateSummaryList[?DomainName=='spoke-apps.lab'].CertificateArn" --output json |
      jq -er 'if length > 1 then error("Certificados duplicados") else .[0] // "" end')"
    if [[ -z "$arn" ]]; then
      umask 077
      temporary="$(mktemp -d)"
      trap 'rm -f "$temporary/key.pem" "$temporary/cert.pem"; rmdir "$temporary"' EXIT
      openssl req -x509 -newkey rsa:2048 -nodes -sha256 -days 30 \
        -subj /CN=spoke-apps.lab -addext subjectAltName=DNS:spoke-apps.lab \
        -addext basicConstraints=critical,CA:FALSE -addext extendedKeyUsage=serverAuth \
        -keyout "$temporary/key.pem" -out "$temporary/cert.pem" >&2
      arn="$(uat acm import-certificate --certificate "fileb://$temporary/cert.pem" \
        --private-key "fileb://$temporary/key.pem" --tags Key=Name,Value=spoke-apps-ui-lab \
        --query CertificateArn --output text)"
    fi
    uat acm list-tags-for-certificate --certificate-arn "$arn" |
      jq -e 'any(.Tags[]; .Key=="Name" and .Value=="spoke-apps-ui-lab")' >/dev/null
  fi
  [[ "$arn" =~ ^arn:aws:acm:us-east-1:${uat_account}:certificate/[a-f0-9-]{36}$ ]]
  uat acm describe-certificate --certificate-arn "$arn" |
    jq -e '.Certificate.Status=="ISSUED"' >/dev/null
  uat acm get-certificate --certificate-arn "$arn" --query Certificate --output text |
    openssl x509 -checkend 86400 -noout >&2
  printf '%s\n' "$arn"
)

spoke_alb_class_manifest() {
  local domain="$1" cert="$2" networks="$3" cidrs="$4"
  case "$domain" in faturas|ping) ;; *) return 1;; esac
  jq -n --arg domain "$domain" --arg cert "$cert" --argjson subnets "$networks" --argjson cidr "$cidrs" '
    ($domain+"-lab-ui") as $name |
    {apiVersion:"v1",kind:"List",items:[
      {apiVersion:"eks.amazonaws.com/v1",kind:"IngressClassParams",metadata:{name:$name},
       spec:{scheme:"internet-facing",ipAddressType:"ipv4",targetType:"ip",
        namespaceSelector:{matchLabels:{"kubernetes.io/metadata.name":$domain}},
        certificateARNs:[$cert],inboundCIDRs:$cidr,subnets:{ids:$subnets},
        sslPolicy:"ELBSecurityPolicy-TLS13-1-2-2021-06"}},
      {apiVersion:"networking.k8s.io/v1",kind:"IngressClass",metadata:{name:$name},
       spec:{controller:"eks.amazonaws.com/alb",parameters:{apiGroup:"eks.amazonaws.com",
        kind:"IngressClassParams",name:$name,scope:"Cluster"}}}
    ]}'
}

spoke_alb_publish() {
  local domain="$1" cluster="$2" repo="$3" cert="$4" networks="$5" cidrs="$6"
  case "$domain/$cluster" in faturas/pci|ping/nonpci) ;; *) return 1;; esac
  spoke_alb_class_manifest "$domain" "$cert" "$networks" "$cidrs" |
    uat_workload_kubectl "$cluster" apply -f - || return
  uat_local_application "uat-$domain-ui" "$repo"
}

spoke_alb_check() {
  local domain="$1" cluster="$2" cert="$3" host pem pin
  case "$domain/$cluster" in faturas/pci|ping/nonpci) ;; *) return 1;; esac
  host="$(uat_workload_kubectl "$cluster" -n "$domain" get ingress "$domain-lab-ui" \
    -o jsonpath='{.status.loadBalancer.ingress[0].hostname}')" || return
  [[ "$host" =~ ^[a-zA-Z0-9-]+\.us-east-1\.elb\.amazonaws\.com$ ]] || {
    echo 'DNS público do ALB ainda não confirmado.' >&2
    return 1
  }
  pem="$(uat acm get-certificate --certificate-arn "$cert" --query Certificate --output text)" || return
  pin="$(openssl x509 -pubkey -noout <<< "$pem" | openssl pkey -pubin -outform DER |
    openssl dgst -sha256 -binary | openssl base64 -A)" || return
  curl --insecure --pinnedpubkey "sha256//$pin" --fail --silent --show-error \
    --max-time 10 --retry 24 --retry-all-errors --retry-delay 5 --retry-max-time 180 \
    --output /dev/null "https://$host/" || return
  printf '%s: https://%s/\n' "$domain" "$host"
  openssl x509 -noout -fingerprint -sha256 <<< "$pem"
}

spoke_alb_remove() {
  local domain="$1" cluster="$2"
  case "$domain/$cluster" in faturas/pci|ping/nonpci) ;; *) return 1;; esac
  uat_management -n argocd delete application "uat-$domain-ui" --ignore-not-found --wait --timeout=2m || return
  uat_workload_kubectl "$cluster" -n "$domain" delete ingress "$domain-lab-ui" \
    --ignore-not-found --wait --timeout=10m || return
  uat_workload_kubectl "$cluster" delete ingressclass "$domain-lab-ui" --ignore-not-found || return
  uat_workload_kubectl "$cluster" delete ingressclassparams "$domain-lab-ui" --ignore-not-found
}
