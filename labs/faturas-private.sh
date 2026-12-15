# Carregado depois de uat.sh e uat_connect. Não altera o kubeconfig padrão.
# O relay só transporta TLS; a autenticação AWS do operador fica no cliente.
_faturas_open_nonpci() {
  local name=entity-a-uat-nonpci description hostname code port
  [[ "${uat_account:-}" =~ ^[0-9]{12}$ && "${management_arn:-}" == "arn:aws:eks:us-east-1:${uat_account}:cluster/entity-a-uat-management" ]] || return 1
  faturas_nonpci_cluster_arn="arn:aws:eks:us-east-1:$uat_account:cluster/$name"
  description="$(uat eks describe-cluster --name "$name" --output json)" || return 1
  hostname="$(jq -er --arg arn "$faturas_nonpci_cluster_arn" '
    .cluster | select(.arn == $arn and .status == "ACTIVE"
      and .resourcesVpcConfig.endpointPrivateAccess and (.resourcesVpcConfig.endpointPublicAccess == false))
    | .endpoint | capture("^https://(?<host>[A-Za-z0-9.-]+[.](eks[.]amazonaws[.]com|api[.]aws))$").host
  ' <<< "$description")" || { echo 'API EKS Non-PCI privada não confirmada.' >&2; return 1; }

  faturas_nonpci_dir="$(mktemp -d)" || return 1
  uat eks update-kubeconfig --name entity-a-uat-management --dry-run \
    --kubeconfig "$faturas_nonpci_dir/management.empty" > "$faturas_nonpci_dir/management" || return 1
  uat eks update-kubeconfig --name "$name" --dry-run \
    --kubeconfig "$faturas_nonpci_dir/nonpci.empty" > "$faturas_nonpci_dir/nonpci" || return 1
  chmod 600 "$faturas_nonpci_dir/management" "$faturas_nonpci_dir/nonpci" || return 1
  local management=(kubectl --kubeconfig "$faturas_nonpci_dir/management" --context "$management_arn")
  local pod="faturas-relay-$RANDOM-$RANDOM"

  code="$(cat <<'PY'
import asyncio
import contextlib
import sys

async def transfer(reader, writer):
    while data := await reader.read(65536):
        writer.write(data)
        await writer.drain()
    writer.write_eof()

async def relay(reader, writer):
    upstream = None
    try:
        source, upstream = await asyncio.wait_for(
            asyncio.open_connection(sys.argv[1], 443), timeout=10
        )
        async with asyncio.TaskGroup() as group:
            group.create_task(transfer(reader, upstream))
            group.create_task(transfer(source, writer))
    finally:
        for stream in (upstream, writer):
            if stream is not None:
                stream.close()
                with contextlib.suppress(OSError):
                    await stream.wait_closed()

async def main():
    server = await asyncio.start_server(relay, "127.0.0.1", 8443)
    async with server:
        await server.serve_forever()

asyncio.run(main())
PY
)" || return 1
  jq -n --arg pod "$pod" --arg host "$hostname" --arg code "$code" '{
    apiVersion:"v1", kind:"Pod", metadata:{name:$pod},
    spec:{
      automountServiceAccountToken:false, restartPolicy:"Never", activeDeadlineSeconds:1800,
      securityContext:{runAsNonRoot:true,runAsUser:65532,runAsGroup:65532,seccompProfile:{type:"RuntimeDefault"}},
      containers:[{name:"relay",image:"public.ecr.aws/docker/library/python:3.12-alpine",
        command:["python3","-I","-B","-c",$code,$host],
        securityContext:{allowPrivilegeEscalation:false,readOnlyRootFilesystem:true,capabilities:{drop:["ALL"]}},
        resources:{requests:{cpu:"20m",memory:"24Mi"},limits:{cpu:"100m",memory:"64Mi"}}}]
    }
  }' | "${management[@]}" -n default create -f - >&2 || return 1
  faturas_relay_pod="$pod"
  "${management[@]}" -n default wait --for=condition=Ready "pod/$pod" --timeout=5m >&2 || return 1
  "${management[@]}" -n default port-forward --address 127.0.0.1 "pod/$pod" :8443 \
    >"$faturas_nonpci_dir/forward.log" 2>&1 &
  faturas_relay_pid=$!
  for _ in {1..30}; do
    kill -0 "$faturas_relay_pid" 2>/dev/null || break
    port="$(sed -nE 's/^Forwarding from 127[.]0[.]0[.]1:([0-9]+) -> 8443$/\1/p' "$faturas_nonpci_dir/forward.log")"
    [[ "$port" =~ ^[0-9]+$ ]] && break
    sleep 1
  done
  [[ "$port" =~ ^[0-9]+$ ]] || { cat "$faturas_nonpci_dir/forward.log" >&2; return 1; }
  kubectl --kubeconfig "$faturas_nonpci_dir/nonpci" config set-cluster "$faturas_nonpci_cluster_arn" \
    --server="https://127.0.0.1:$port" --tls-server-name="$hostname" >/dev/null || return 1
  faturas_nonpci_open=true
}

faturas_open_nonpci() {
  [[ "${faturas_nonpci_open:-}" == true ]] && return 0
  _faturas_open_nonpci || { faturas_close_nonpci; return 1; }
}

faturas_close_nonpci() {
  if [[ -n "${faturas_relay_pid:-}" ]]; then
    kill "$faturas_relay_pid" 2>/dev/null || true
    wait "$faturas_relay_pid" 2>/dev/null || true
  fi
  if [[ -n "${faturas_nonpci_dir:-}" ]]; then
    if [[ -n "${faturas_relay_pod:-}" ]]; then
      kubectl --kubeconfig "$faturas_nonpci_dir/management" --context "$management_arn" \
        --request-timeout=15s -n default delete "pod/$faturas_relay_pod" \
        --wait=false --ignore-not-found >&2 || echo 'Limpe o Pod relay após a sessão (prazo de execução: 30 minutos).' >&2
    fi
    rm -f "$faturas_nonpci_dir"/{management,nonpci,forward.log}
    rmdir "$faturas_nonpci_dir"
  fi
  unset faturas_relay_pid faturas_relay_pod faturas_nonpci_dir faturas_nonpci_open
}

faturas_nonpci_exec() {
  if [[ "${faturas_nonpci_open:-}" == true ]]; then
    kubectl --kubeconfig "$faturas_nonpci_dir/nonpci" --context "$faturas_nonpci_cluster_arn" "$@"
  else
    (trap faturas_close_nonpci EXIT; faturas_open_nonpci && faturas_nonpci_exec "$@")
  fi
}

faturas_bootstrap_nonpci() {
  faturas_nonpci_exec apply -f workflow-plane/argocd/nonpci/bootstrap/rbac.yaml \
    -f foundation/stacks/eks/manifests/small-nodepool.yaml
}
