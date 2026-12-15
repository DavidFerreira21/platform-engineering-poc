# Carregar depois de uat.sh e workload-private.sh. As Applications são declaradas
# no Git; os helpers preparam o bootstrap e injetam apenas valores deste ambiente.
obs_param() {
  local file="$1"
  case "$file" in amp-workspace-id|amp-remote-write-url|loki-bucket-name|tempo-bucket-name|region) ;;
    *) return 1;;
  esac
  uat ssm get-parameter --name "/platform/entity-a/uat/observability/$file" --query Parameter.Value --output text
}

obs_context() {
  obs_repository="$(PYTHONPATH=labs python3 -Bc 'from check_config import origin_url; print(origin_url())')" || return
  obs_workspace="$(obs_param amp-workspace-id)" || return
  obs_remote_write="$(obs_param amp-remote-write-url)" || return
  obs_loki_bucket="$(obs_param loki-bucket-name)" || return
  obs_tempo_bucket="$(obs_param tempo-bucket-name)" || return
  [[ "$(obs_param region)" == us-east-1 && "$obs_workspace" =~ ^ws-[a-f0-9-]{36}$ &&
    "$obs_remote_write" == "https://aps-workspaces.us-east-1.amazonaws.com/workspaces/$obs_workspace/api/v1/remote_write" &&
    "$obs_loki_bucket" == "entity-a-uat-$uat_account-observability-loki" &&
    "$obs_tempo_bucket" == "entity-a-uat-$uat_account-observability-tempo" ]] ||
    { echo 'Metadados de observabilidade não correspondem à UAT.' >&2; return 1; }
  uat amp describe-workspace --workspace-id "$obs_workspace" --output json |
    jq -e --arg arn "arn:aws:aps:us-east-1:$uat_account:workspace/$obs_workspace"       '.workspace.arn == $arn and .workspace.status.statusCode == "ACTIVE"' >/dev/null
}

obs_install_identities() {
  uat s3api head-bucket --bucket "$obs_loki_bucket" --expected-bucket-owner "$uat_account" || return
  uat s3api head-bucket --bucket "$obs_tempo_bucket" --expected-bucket-owner "$uat_account" || return
  uat cloudformation deploy --stack-name entity-a-uat-observability-identity     --template-file foundation/iam/observability/pod-identity.yaml     --parameter-overrides "AmpWorkspaceId=$obs_workspace"     --capabilities CAPABILITY_NAMED_IAM --no-fail-on-empty-changeset
}

obs_enable_management() {
  uat_management apply -f observability-plane/uat/bootstrap/management-rbac.yaml || return
  sed -e "s|MANAGEMENT_EKS_ARN|$management_arn|g" -e "s|GIT_REPOSITORY|$obs_repository|g"     workflow-plane/argocd/hub/bootstrap/uat.yaml | hub apply -f -
}

obs_hub_backend() {
  local app="$1" file chart
  case "$app" in uat-loki|uat-tempo) ;; *) return 1;; esac
  file="workflow-plane/argocd/hub/catalog/spoke-uat/$app.yaml"
  chart="$(awk '/^[[:space:]]*targetRevision:/ {print $2; exit}' "$file")"
  sed -e "s|MANAGEMENT_EKS_ARN|$management_arn|g"       -e "s|LOKI_BUCKET_NAME|$obs_loki_bucket|g" -e "s|TEMPO_BUCKET_NAME|$obs_tempo_bucket|g"       "$file" | hub apply -f - || return
  hub -n argocd wait "application/$app" --for="jsonpath={.status.sync.revision}=$chart" --timeout=15m || return
  hub -n argocd wait "application/$app" --for='jsonpath={.status.sync.status}=Synced' --timeout=15m || return
  hub -n argocd wait "application/$app" --for='jsonpath={.status.health.status}=Healthy' --timeout=15m
}

obs_local_projects() {
  # Esse cadastro preserva o projeto de Ping e só concede a ele o namespace
  # adicional permitido no mesmo Non-PCI; PCI não é modificado.
  local endpoint
  uat_workload_kubectl nonpci apply -f observability-plane/uat/bootstrap/nonpci-rbac.yaml || return
  sed "s|GIT_REPOSITORY|$obs_repository|g" workflow-plane/argocd/management/uat/observability/project.yaml |
    uat_management apply -f - || return
  endpoint="$(uat_management -n argocd get secret entity-a-uat-nonpci -o jsonpath='{.data.server}' | base64 -d)" || return
  [[ "$endpoint" =~ ^https://[A-Za-z0-9.-]+[.](eks[.]amazonaws[.]com|api[.]aws)$ ]] || return 1
  local patch
  patch="$(jq -nc --arg endpoint "$endpoint"     '{spec:{destinations:[{server:$endpoint,namespace:"ping"},{server:$endpoint,namespace:"observability"}]}}')" || return
  uat_management -n argocd patch appproject ping-uat --type=merge --patch "$patch" || return
  patch="$(jq -nc '{data:{namespaces:("ping,observability"|@base64)}}')" || return
  uat_management -n argocd patch secret entity-a-uat-nonpci --type=merge --patch "$patch"
}

obs_apply_local() {
  local unit="$1" manifest values=""
  case "$unit" in gateway|gateway-network|management-collector|nonpci-collector|management-runtime|nonpci-runtime) ;; *) return 1;; esac
  manifest="workflow-plane/argocd/management/uat/observability/uat-otel-$unit.yaml"
  local rendered
  rendered="$(sed -e "s|GIT_REPOSITORY|$obs_repository|g" -e "s|GIT_REVISION|$revision|g" "$manifest")" || return
  case "$unit" in
    management-runtime) values="$(jq -nc --arg url "$obs_remote_write" '{ampRemoteWriteUrl:$url}')" || return ;;
    nonpci-runtime) values="$(jq -nc --arg url "$obs_remote_write" --arg gateway "${obs_gateway:?}" '{ampRemoteWriteUrl:$url,gatewayEndpoint:$gateway}')" || return ;;
  esac
  if [[ -n "$values" ]]; then
    python3 -c 'import sys, json, yaml
source = yaml.safe_load(sys.argv[1])
source["spec"]["source"]["helm"] = {"valuesObject": json.loads(sys.argv[2])}
print(json.dumps(source))' "$rendered" "$values" |
      uat_management apply -f - || return
  elif [[ "$unit" == nonpci-collector ]]; then
    # Alterar o destino aciona rollout pelo Argo; o processo lê o ConfigMap no start.
    python3 -c 'import sys, json, yaml
source = yaml.safe_load(sys.argv[1])
source["spec"]["source"]["kustomize"] = {
    "patches": [{
        "target": {"kind": "DaemonSet", "name": "otel-collector"},
        "patch": json.dumps({"apiVersion": "apps/v1", "kind": "DaemonSet",
                             "metadata": {"name": "otel-collector"},
                             "spec": {"template": {"metadata": {"annotations": {
                                 "observability.platform.io/gateway-endpoint": sys.argv[2]}}}}})
    }],
}
print(json.dumps(source))' "$rendered" "${obs_gateway:?}" |
      uat_management apply -f - || return
  else
    printf '%s\n' "$rendered" | uat_management apply -f - || return
  fi
  uat_management -n argocd wait "application/uat-otel-$unit" --for="jsonpath={.status.sync.revision}=$revision" --timeout=15m || return
  uat_management -n argocd wait "application/uat-otel-$unit" --for='jsonpath={.status.sync.status}=Synced' --timeout=15m || return
  uat_management -n argocd wait "application/uat-otel-$unit" --for='jsonpath={.status.health.status}=Healthy' --timeout=15m
}

obs_subnet_group() {
  local group="$1" vpc="$2" ids inventory
  case "$group" in management|web-nonpci) ;; *) return 1;; esac
  ids="$(uat ssm get-parameter --name "/platform/entity-a/uat/network/$group-subnet-ids" --query Parameter.Value --output text)" || return
  [[ "$ids" =~ ^subnet-[a-f0-9]+,subnet-[a-f0-9]+,subnet-[a-f0-9]+$ ]] || return 1
  local -a subnet_ids
  IFS=, read -r -a subnet_ids <<< "$ids"
  inventory="$(uat ec2 describe-subnets --subnet-ids "${subnet_ids[@]}" --output json)" || return
  jq -ce --arg role "$group" --arg vpc "$vpc" --arg ids "$ids" --arg owner "$uat_account" '
    .Subnets | select(length==3 and ([.[].AvailabilityZone]|unique|length)==3 and
      ([.[].SubnetId]|sort)==($ids|split(",")|sort)) |
    select(all(.[]; .VpcId==$vpc and .OwnerId==$owner and .State=="available" and
      .MapPublicIpOnLaunch==false and any(.Tags[]?; .Key=="Tier" and .Value==$role))) |
    sort_by(.AvailabilityZone) | map({id:.SubnetId, cidr:.CidrBlock})' <<< "$inventory"
}

obs_nodeport_endpoint() {
  local vpc mgmt node ip port
  vpc="$(uat ssm get-parameter --name /platform/entity-a/uat/network/vpc-id --query Parameter.Value --output text)" || return
  [[ "$vpc" =~ ^vpc-[a-f0-9]+$ ]] || return 1
  mgmt="$(obs_subnet_group management "$vpc")" || return
  port="$(uat_management -n observability get svc otel-gateway-nodeport -o json |
    jq -er 'select(.spec.type=="NodePort" and .spec.externalTrafficPolicy=="Local") |
      .spec.ports[] | select(.name=="otlp-grpc" and .nodePort==30417) | .nodePort')" || return
  node="$(uat_management -n observability get pods -l app.kubernetes.io/name=otel-gateway -o json |
    jq -er '[.items[] | select(.metadata.deletionTimestamp==null and
      any(.status.conditions[]?; .type=="Ready" and .status=="True")) | .spec.nodeName]
      | sort | first')" || return
  ip="$(uat_management get node "$node" -o json |
    jq -er 'select(any(.status.conditions[]?; .type=="Ready" and .status=="True")) |
      [.status.addresses[] | select(.type=="InternalIP") | .address] | first')" || return
  python3 -c 'import ipaddress, json, sys
ip = ipaddress.IPv4Address(sys.argv[1])
subnets = [ipaddress.IPv4Network(s["cidr"]) for s in json.loads(sys.argv[2])]
if not any(ip in subnet and subnet.subnet_of(private) for subnet in subnets
           for private in map(ipaddress.IPv4Network, ("10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16"))):
    sys.exit("O nó do Gateway não usa um IP das sub-redes privadas Management.")
print(f"{ip}:{sys.argv[3]}")' "$ip" "$mgmt" "$port"
}
