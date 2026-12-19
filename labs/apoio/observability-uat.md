# Aceite e desmontagem da observabilidade da UAT

Faça estas verificações após as [três etapas da Spoke](../26a-uat-observability-infra.md). Nenhum dos três sinais depende do Grafana do Hub para a primeira verificação. Não inclua dados de cartões, planos, credenciais ou payloads reais.

## Diagnóstico da Etapa 26a

O Workflow pode encerrar com `Succeeded` depois de registrar uma negativa do OPA. Confirme a fase do IaCStack e a decisão do nó `decision` antes de prosseguir. Com o Hub conectado, consulte só a execução atual e o resumo da decisão.

```bash
source labs/hub.sh
hub_connect
hub -n contoso-bank-uat get iacstack contoso-bank-uat-observability
workflow="$(hub -n contoso-bank-uat get iacstack contoso-bank-uat-observability -o jsonpath='{.status.execution.workflow}')"
hub -n argo-workflows get workflow "${workflow:?}" -o json |
  jq -r '.status.nodes[] | select(.displayName=="decision") | .outputs.parameters[]? | select(.name=="decision") | .value'
```

Se o módulo de observabilidade recusar o NodePort, confira os parâmetros SSM da VPC e das sub-redes PCI e Non-PCI, a conta, a tag `Tier`, os CIDRs e o grupo do Management. Compare a revisão do EKS e da pipeline com o checkout publicado. Para trocar um pacote OPA, drene as execuções, confira a referência do WorkflowTemplate e faça prune explícito apenas da versão obsoleta sem consumidores ativos. Preserve a aprovação humana e gere outro plano para a revisão corrigida.

## 1. Confirmar configuração e saúde

```bash
source labs/uat.sh
source labs/workload-private.sh
source labs/observability-uat.sh
uat_connect 26c
obs_context
obs_nodeport_endpoint
hub -n argocd get applications uat-loki uat-tempo contoso-bank-uat-observability
uat_management -n argocd get applications uat-otel-gateway uat-otel-gateway-network \
  uat-otel-management-collector uat-otel-nonpci-collector uat-otel-pci-collector uat-otel-pci-runtime
uat_management -n observability get deployment,daemonset,statefulset,service
uat_workload_kubectl nonpci -n observability get daemonset,service
uat_workload_kubectl pci -n observability get daemonset,service
```

O IP do NodePort deve pertencer a uma sub-rede privada do Management na VPC UAT. Se o Gateway tiver mudado de nó, repita a Etapa 26c e confira o novo endereço do coletor. Os backends de leitura e o Service de ingestão do Collector são ClusterIP. As identidades dos Collectors escrevem no AMP; não podem ler os buckets. Os backends escrevem apenas no próprio bucket.

## 2. Gerar e consultar sinais do Non-PCI

O próximo bloco é um teste, não um deploy da aplicação. Os Jobs sintéticos expiram automaticamente. Use um identificador novo para distinguir os sinais do teste. O Collector já deve estar pronto no nó que executa o Job. O BusyBox precisa de um comando explícito. Para o telemetrygen, mova o subcomando `traces` e suas opções para `args` para preservar o executável da imagem. Com `command: [traces, ...]`, o Pod falha ao iniciar.

```bash
start="$(date +%s)"
marker="telemetry-smoke-$start"
printf 'Identificador do teste: %s\n' "$marker"
uat_workload_kubectl nonpci -n observability create job "$marker-log" \
  --image=docker.io/library/busybox:1.37.0 \
  --dry-run=client -o json -- /bin/sh -c "sleep 12; echo $marker; sleep 6; echo $marker; sleep 3" |
  jq '.spec.ttlSecondsAfterFinished=120 | .spec.backoffLimit=0 |
      .spec.template.spec.automountServiceAccountToken=false' |
  uat_workload_kubectl nonpci apply -f -
uat_workload_kubectl nonpci -n observability create job "$marker-trace" \
  --image=ghcr.io/open-telemetry/opentelemetry-collector-contrib/telemetrygen:v0.143.0 \
  --dry-run=client -o json -- traces --service "$marker" --traces 3 \
  --otlp-endpoint otel-collector.observability.svc.cluster.local:4317 --otlp-insecure |
  jq '.spec.ttlSecondsAfterFinished=120 | .spec.backoffLimit=0 |
      .spec.template.spec.automountServiceAccountToken=false |
      .spec.template.spec.containers[0] |= (.args = .command | del(.command))' |
  uat_workload_kubectl nonpci apply -f -
```

Em um terminal autorizado, execute `uat_management -n observability port-forward --address 127.0.0.1 svc/loki 3100:3100`; em outro, faça o mesmo para `svc/tempo 3200:3200`. No terminal dos Jobs, preserve `marker` e `start`. Aguarde a conclusão dos dois Jobs e repita as consultas até os sinais ficarem disponíveis. Confira dois registros e três traces no intervalo do teste.

```bash
curl --fail --get http://127.0.0.1:3100/loki/api/v1/query_range \
  --data-urlencode "query={k8s_namespace_name=\"observability\"} |= \"$marker\"" |
  jq -e '([.data.result[]?.values[]?] | length) == 2'
curl --fail --get http://127.0.0.1:3200/api/search \
  --data-urlencode "start=$start" --data-urlencode "end=$(date +%s)" \
  --data-urlencode "q={ resource.service.name = \"$marker\" }" |
  jq -e '(.traces|length)==3'
```

Para o AMP, use o [endpoint de consulta Prometheus com SigV4](https://docs.aws.amazon.com/prometheus/latest/userguide/AMP-onboard-query-APIs.html), autentique com o perfil autorizado da UAT e consulte `up{job="spoke-argocd-application-controller"}`. Uma série de valor `1` no workspace UAT comprova o caminho de métricas do Management. O Non-PCI aceita métricas OTLP de aplicações instrumentadas; o Ping atual não exporta métricas nem traces sozinho. Quando o cliente de teste enviar métricas, confirme uma série identificada como Non-PCI no mesmo workspace.

### Conferir persistência e distinguir os logs do Ping

A consulta pode retornar dados em memória. Para verificar a escrita na UAT descartável, compare a quantidade de objetos antes e depois do teste. Com o túnel do Loki ativo, o POST solicita a gravação dos blocos pendentes de todos os streams do lab. O Tempo grava em segundo plano. Aguarde a compactação dos blocos e repita a listagem se necessário.

```bash
curl -fsS -X POST http://127.0.0.1:3100/flush
for bucket in "$obs_loki_bucket" "$obs_tempo_bucket"; do
  uat s3api list-objects-v2 --bucket "$bucket" --expected-bucket-owner "$uat_account" |
    jq '{objetos: (.Contents // [] | length),
         blocos_loki: ([.Contents[]? | select(.Key | startswith("fake/"))] | length),
         blocos_tempo: ([.Contents[]? | select(.Key | endswith("/data.parquet"))] | length)}'
done
```

O Ping usa o httpd do BusyBox sem log de acesso. A resposta `pong` sozinha pode deixar a consulta vazia. Para testar o caminho do namespace `ping` sem alterar a imagem, escreva uma linha sintética na saída do processo principal somente após conferir a resposta. Repita a consulta após o envio pelo coletor.

```bash
uat_workload_kubectl nonpci -n ping exec deployment/ping -- sh -ec '
  test "$(wget -qO- http://ping/healthz)" = pong
  echo "$1 check=ping result=pong" > /proc/1/fd/1
' sh "$marker"
curl -fsSG http://127.0.0.1:3100/loki/api/v1/query_range \
  --data-urlencode "query={k8s_namespace_name=\"ping\"} |= \"$marker\"" |
  jq -e 'any(.data.result[]?; (.values|length)>0)'
```

Na execução de 19/12/2026, as consultas retornaram dois logs do Job, um marcador do Ping e três traces. O AMP retornou `up=1` para o Argo CD local. Confirmamos blocos no bucket do Loki e arquivos `data.parquet` e `meta.json` no bucket do Tempo. Esse ensaio anterior à inclusão do PCI não cobre leitura após reinício.

### Consultar as sondas do Faturas no PCI

Depois da 26c, aguarde ao menos dois ciclos das sondas de 15 segundos. Com o túnel local do Loki aberto, conte os acessos por rota sem imprimir as linhas. Cada consulta deve retornar pelo menos um registro. O coletor começa no fim dos arquivos e não importa o histórico do Pod.

```bash
for route in health ready; do
  curl -fsSG http://127.0.0.1:3100/loki/api/v1/query_range --data-urlencode since=5m \
    --data-urlencode "query={k8s_cluster_name=\"contoso-bank-uat-pci\",k8s_namespace_name=\"faturas\"} |= \"GET /$route HTTP/\"" |
    jq -e '[.data.result[]?.values[]?] | length | select(. > 0)' || break
done
```

Na UAT em 19/12/2026, o Loki retornou seis registros de `/health` e cinco de `/ready`, todos HTTP 200. Após o flush, a quantidade de blocos no bucket do Loki passou de três para quatro. As contagens variam com o intervalo de consulta. Esse teste cobre as sondas do Faturas, sem validar traces de negócio ou recuperação após reinício.

Se não houver resultados, confira o rollout do DaemonSet PCI, a origem `web-pci` no security group do Management e o endereço atual do Gateway. O lab usa dados fictícios e não comprova segregação de leitura entre os clusters.

## 3. Desmontar na ordem inversa

Antes de excluir cada Application abaixo, pause a sincronização automática e confira o contexto do Argo e a árvore de recursos. Se usar a interface do Argo CD, escolha exclusão **em cascata** e aguarde os recursos da árvore sumirem. Excluir apenas o objeto Application pelo Kubernetes, sem finalizer de recursos, não remove os workloads. Não force finalizers nem exclua o namespace inteiro como atalho.

1. Remova os Jobs de aceite se ainda existirem. No Argo local, remova primeiro os três coletores (incluindo o scraper do Argo CD local), depois as três Applications de runtime. Remova `uat-otel-gateway-network` e confirme que o Service NodePort sumiu; não há balanceador de ingestão. Depois retire `uat-otel-gateway` e confira os Pods e Services restantes no Management, no PCI e no Non-PCI.
2. No Argo do Hub, remova `uat-loki` e `uat-tempo` após parar a ingestão. Confirme a remoção de StatefulSets, Pods e Services antes de retirar a stack de identidades `contoso-bank-uat-observability-identity` ou mexer nos buckets.
3. Com a pipeline do Hub ainda ativa, confira os dois buckets de **telemetria** antes de qualquer remoção de dados. O destroy não esvazia buckets automaticamente. Só faça limpeza do conteúdo do próprio ensaio após revisar o que será apagado. Peça o destroy explícito de `contoso-bank-uat-observability` no IaCStack e aprove o plano de destruição. Esse passo remove AMP, buckets vazios, regras do NodePort e parâmetros SSM sem tocar Faturas ou state do Terraform.
4. Só siga com [o teardown UAT](teardown-uat.md) depois de confirmar que não há dependências de observabilidade no VPC/EKS. Grafana e PrivateLink do Hub não fazem parte desta etapa.
