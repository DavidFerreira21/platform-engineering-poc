# Carregado depois de uat.sh e uat_connect. Não altera o kubeconfig padrão.
# O relay só transporta TLS; a autenticação AWS do operador fica no cliente.
_uat_workload_open() {
  local target="$1" name description hostname code port
  case "$target" in pci|nonpci) name="contoso-bank-uat-$target";; *) return 1;; esac
  [[ "${uat_account:-}" =~ ^[0-9]{12}$ && "${management_arn:-}" == "arn:aws:eks:us-east-1:${uat_account}:cluster/contoso-bank-uat-management" ]] || return 1
  workload_cluster_arn="arn:aws:eks:us-east-1:$uat_account:cluster/$name"
  description="$(uat eks describe-cluster --name "$name" --output json)" || return 1
  hostname="$(jq -er --arg arn "$workload_cluster_arn" '
    .cluster | select(.arn == $arn and .status == "ACTIVE"
      and .resourcesVpcConfig.endpointPrivateAccess and (.resourcesVpcConfig.endpointPublicAccess == false))
    | .endpoint | capture("^https://(?<host>[A-Za-z0-9.-]+[.](eks[.]amazonaws[.]com|api[.]aws))$").host
  ' <<< "$description")" || { echo 'API EKS de workload privada não confirmada.' >&2; return 1; }

  workload_dir="$(mktemp -d)" || return 1
  uat eks update-kubeconfig --name contoso-bank-uat-management --dry-run \
    --kubeconfig "$workload_dir/management.empty" > "$workload_dir/management" || return 1
  uat eks update-kubeconfig --name "$name" --dry-run \
    --kubeconfig "$workload_dir/workload.empty" > "$workload_dir/workload" || return 1
  chmod 600 "$workload_dir/management" "$workload_dir/workload" || return 1
  local management=(kubectl --kubeconfig "$workload_dir/management" --context "$management_arn")
  local pod="workload-relay-$RANDOM-$RANDOM"

  code="$(cat <<'PY'
import asyncio
import contextlib
import errno
import sys

async def transfer(reader, writer):
    while data := await reader.read(65536):
        writer.write(data)
        await writer.drain()
    try:
        writer.write_eof()
    except OSError as exc:
        if exc.errno != errno.ENOTCONN:
            raise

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
  # No Linux, 0100007F:20FB em estado 0A é 127.0.0.1:8443 em LISTEN.
  # A sonda local não abre conexões com o EKS nem expõe o relay na rede do Pod.
  jq -n --arg pod "$pod" --arg host "$hostname" --arg code "$code" '{
    apiVersion:"v1", kind:"Pod", metadata:{name:$pod},
    spec:{
      automountServiceAccountToken:false, restartPolicy:"Never", activeDeadlineSeconds:1800,
      securityContext:{runAsNonRoot:true,runAsUser:65532,runAsGroup:65532,seccompProfile:{type:"RuntimeDefault"}},
      containers:[{name:"relay",image:"public.ecr.aws/docker/library/python:3.12-alpine",
        command:["python3","-I","-B","-c",$code,$host],
        readinessProbe:{
          exec:{command:["grep","-Eq","^[[:space:]]*[0-9]+: 0100007F:20FB [^ ]+ 0A ","/proc/net/tcp"]},
          periodSeconds:2,timeoutSeconds:2
        },
        securityContext:{allowPrivilegeEscalation:false,readOnlyRootFilesystem:true,capabilities:{drop:["ALL"]}},
        resources:{requests:{cpu:"20m",memory:"24Mi"},limits:{cpu:"100m",memory:"64Mi"}}}]
    }
  }' | "${management[@]}" -n default create -f - >&2 || return 1
  workload_relay_pod="$pod"
  "${management[@]}" -n default wait --for=condition=Ready "pod/$pod" --timeout=5m >&2 || return 1
  "${management[@]}" -n default port-forward --address 127.0.0.1 "pod/$pod" :8443 \
    >"$workload_dir/forward.log" 2>&1 &
  workload_relay_pid=$!
  for _ in {1..30}; do
    kill -0 "$workload_relay_pid" 2>/dev/null || break
    port="$(sed -nE 's/^Forwarding from 127[.]0[.]0[.]1:([0-9]+) -> 8443$/\1/p' "$workload_dir/forward.log")"
    [[ "$port" =~ ^[0-9]+$ ]] && break
    sleep 1
  done
  [[ "$port" =~ ^[0-9]+$ ]] || { cat "$workload_dir/forward.log" >&2; return 1; }
  kubectl --kubeconfig "$workload_dir/workload" config set-cluster "$workload_cluster_arn" \
    --server="https://127.0.0.1:$port" --tls-server-name="$hostname" >/dev/null || return 1
  workload_open=true
}

uat_workload_open() {
  _uat_workload_open "$1" || { uat_workload_close; return 1; }
}

uat_workload_close() {
  if [[ -n "${workload_relay_pid:-}" ]]; then
    kill "$workload_relay_pid" 2>/dev/null || true
    wait "$workload_relay_pid" 2>/dev/null || true
  fi
  if [[ -n "${workload_dir:-}" ]]; then
    if [[ -n "${workload_relay_pod:-}" ]]; then
      kubectl --kubeconfig "$workload_dir/management" --context "$management_arn" \
        --request-timeout=15s -n default delete "pod/$workload_relay_pod" \
        --wait=false --ignore-not-found >&2 || echo 'Limpe o Pod relay após a sessão (prazo de execução: 30 minutos).' >&2
    fi
    rm -f "$workload_dir"/{management,workload,forward.log}
    rmdir "$workload_dir"
  fi
  unset workload_relay_pid workload_relay_pod workload_dir workload_open
}

uat_workload_kubectl() (
  local target="$1"
  shift
  trap uat_workload_close EXIT
  uat_workload_open "$target" || return 1
  kubectl --kubeconfig "$workload_dir/workload" --context "$workload_cluster_arn" "$@"
)
