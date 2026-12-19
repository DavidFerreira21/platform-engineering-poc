# shellcheck shell=bash
# Source somente após labs/uat.sh e uat_connect.
#
# Descobre apenas os dois destinos esperados; nenhuma tag ou nome arbitrário do SSM
# determina quais clusters recebem autorização.

uat_argocd_local_identity() {
  [[ "${uat_account:-}" =~ ^[0-9]{12}$ ]] || { echo 'Execute uat_connect e confira a UAT.' >&2; return 1; }
  uat cloudformation deploy \
    --stack-name contoso-bank-uat-argocd-local-identity \
    --template-file foundation/iam/argocd-local/pod-identity.yaml \
    --capabilities CAPABILITY_NAMED_IAM --no-fail-on-empty-changeset
}

uat_argocd_local_clusters() (
  set -euo pipefail
  [[ "${uat_account:-}" =~ ^[0-9]{12}$ ]] || { echo 'Execute uat_connect e confira a UAT.' >&2; exit 1; }
  local profile ns project cluster_resources prefix name endpoint ca cluster config configs=()
  for profile in pci nonpci; do
    case "$profile" in
      pci) ns=faturas,observability; cluster_resources=true ;;
      nonpci) ns=ping,observability; cluster_resources=false ;;
    esac
    case "$profile" in
      pci) project=faturas-uat ;;
      nonpci) project=ping-uat ;;
    esac
    prefix="/platform/contoso-bank/uat/eks/$profile"
    name="$(uat ssm get-parameter --name "$prefix/cluster-name" --query Parameter.Value --output text)" || exit 1
    endpoint="$(uat ssm get-parameter --name "$prefix/cluster-endpoint" --query Parameter.Value --output text)" || exit 1
    [[ "$name" == "contoso-bank-uat-$profile" ]] || { echo "Nome inesperado no Bridge para $profile." >&2; exit 1; }
    cluster="$(uat eks describe-cluster --name "$name" --output json)" || exit 1
    # Compare ARN, endpoint, API privada e status; a CA oficial fica só no cluster.
    ca="$(jq -er --arg endpoint "$endpoint" --arg arn "arn:aws:eks:us-east-1:$uat_account:cluster/$name" '
      .cluster
      | select(.arn == $arn and .status == "ACTIVE" and .endpoint == $endpoint)
      | select(.resourcesVpcConfig.endpointPrivateAccess == true and .resourcesVpcConfig.endpointPublicAccess == false)
      | .certificateAuthority.data | select(type == "string" and length > 0)
    ' <<< "$cluster")" || { echo "Bridge diverge do EKS privado para $name." >&2; exit 1; }
    config="$(jq -n \
      --arg cluster_resources "$cluster_resources" --arg name "$name" --arg endpoint "$endpoint" --arg ca "$ca" --arg ns "$ns" --arg project "$project" \
      --arg role "arn:aws:iam::$uat_account:role/contoso-bank-uat-argocd-$profile" --arg profile "$profile" '
      {
        apiVersion:"v1",kind:"Secret",type:"Opaque",
        metadata:{name:$name,namespace:"argocd",labels:{
          "argocd.argoproj.io/secret-type":"cluster",
          "platform.iacstack.io/workload-tier":$profile
        }},
        stringData:{name:$name,server:$endpoint,namespaces:$ns,clusterResources:$cluster_resources,project:$project,
          config:({awsAuthConfig:{clusterName:$name,roleARN:$role},
                   tlsClientConfig:{insecure:false,caData:$ca}} | tojson)
        }
      }
    ')" || exit 1
    configs+=("$config")
  done
  printf '%s\n' "${configs[@]}" | jq -s '{apiVersion:"v1",kind:"List",items:.}' | uat_management apply -f -
)
