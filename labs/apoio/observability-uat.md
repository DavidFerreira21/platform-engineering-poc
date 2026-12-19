# Aceite e desmontagem da observabilidade da UAT

Faça estas verificações após as [três etapas da Spoke](../26a-uat-observability-infra.md). Nenhum dos três sinais depende do Grafana do Hub para a primeira verificação. Não inclua dados de cartões, planos, credenciais ou payloads reais.

## Diagnóstico da Etapa 26a

O Workflow pode encerrar com `Succeeded` depois de registrar uma negativa do OPA. Confirme a fase do IaCStack e a decisão do nó `decision` antes de prosseguir. Com o Hub conectado, consulte só a execução atual e o resumo da decisão.

```bash
source labs/hub.sh
hub_connect
hub -n contoso-bank-uat get iacstack entity-a-uat-observability
workflow="$(hub -n contoso-bank-uat get iacstack entity-a-uat-observability -o jsonpath='{.status.execution.workflow}')"
hub -n argo-workflows get workflow "${workflow:?}" -o json |
  jq -r '.status.nodes[] | select(.displayName=="decision") | .outputs.parameters[]? | select(.name=="decision") | .value'
```

Se o módulo de observabilidade recusar o NodePort, confira os parâmetros SSM da VPC e das sub-redes Non-PCI, a conta, a tag `Tier`, os CIDRs e o grupo do Management. Compare a revisão do EKS e da pipeline com o checkout publicado. Para trocar um pacote OPA, drene as execuções, confira a referência do WorkflowTemplate e faça prune explícito apenas da versão obsoleta sem consumidores ativos. Preserve a aprovação humana e gere outro plano para a revisão corrigida.

## 1. Confirmar configuração e saúde

```bash
source labs/uat.sh
source labs/workload-private.sh
source labs/observability-uat.sh
uat_connect 26c
obs_context
obs_nodeport_endpoint
hub -n argocd get applications uat-loki uat-tempo entity-a-uat-observability
uat_management -n argocd get applications uat-otel-gateway uat-otel-gateway-network \
  uat-otel-management-collector uat-otel-nonpci-collector
uat_management -n observability get deployment,daemonset,statefulset,service
uat_workload_kubectl nonpci -n observability get daemonset,service
```

O IP do NodePort deve pertencer a uma sub-rede privada do Management na VPC UAT. Se o Gateway tiver mudado de nó, repita a Etapa 26c e confira o novo endereço do coletor. Os backends de leitura e o Service de ingestão do Collector são ClusterIP. As identidades dos Collectors escrevem no AMP; não podem ler os buckets. Os backends escrevem apenas no próprio bucket.

## 2. Gerar e consultar sinais do Non-PCI

O próximo bloco é um teste, não um deploy da aplicação. Os Jobs sintéticos expiram automaticamente. Use um identificador novo para distinguir os sinais do teste. O Collector já deve estar pronto no nó que executa o Job.

```bash
marker="telemetry-smoke-$(date +%s)"
printf 'Identificador do teste: %s\n' "$marker"
uat_workload_kubectl nonpci -n observability create job "$marker-log" \
  --image=docker.io/library/busybox:1.37.0 \
  --dry-run=client -o json -- /bin/sh -c "sleep 6; echo $marker; sleep 2" |
  jq '.spec.ttlSecondsAfterFinished=120 | .spec.backoffLimit=0 |
      .spec.template.spec.automountServiceAccountToken=false' |
  uat_workload_kubectl nonpci apply -f -
uat_workload_kubectl nonpci -n observability create job "$marker-trace" \
  --image=ghcr.io/open-telemetry/opentelemetry-collector-contrib/telemetrygen:v0.143.0 \
  --dry-run=client -o json -- traces --service "$marker" --traces 3 \
  --otlp-endpoint otel-collector.observability.svc.cluster.local:4317 --otlp-insecure |
  jq '.spec.ttlSecondsAfterFinished=120 | .spec.backoffLimit=0 |
      .spec.template.spec.automountServiceAccountToken=false' |
  uat_workload_kubectl nonpci apply -f -
```

Em um terminal autorizado, execute `uat_management -n observability port-forward --address 127.0.0.1 svc/loki 3100:3100`; em outro, faça o mesmo para `svc/tempo 3200:3200`. No terminal de consulta, use o identificador impresso no bloco anterior:

```bash
curl --fail --get http://127.0.0.1:3100/loki/api/v1/query_range \
  --data-urlencode "query={k8s_namespace_name=\"observability\"} |= \"$marker\"" |
  jq -e 'any(.data.result[]?; (.values|length)>0)'
curl --fail --get http://127.0.0.1:3200/api/search \
  --data-urlencode "q={ resource.service.name = \"$marker\" }" |
  jq -e '(.traces|length)>0'
```

Para o AMP, use o [endpoint de consulta Prometheus com SigV4](https://docs.aws.amazon.com/prometheus/latest/userguide/AMP-onboard-query-APIs.html), autentique com o perfil autorizado da UAT e consulte `up{job="spoke-argocd-application-controller"}`. Uma série de valor `1` no workspace UAT comprova o caminho de métricas do Management. O Non-PCI aceita métricas OTLP de aplicações instrumentadas; o Ping atual não exporta métricas nem traces sozinho. Quando o cliente de teste enviar métricas, confirme uma série identificada como Non-PCI no mesmo workspace.

## 3. Desmontar na ordem inversa

Antes de excluir cada Application abaixo, pause a sincronização automática e confira o contexto do Argo e a árvore de recursos. Se usar a interface do Argo CD, escolha exclusão **em cascata** e aguarde os recursos da árvore sumirem. Excluir apenas o objeto Application pelo Kubernetes, sem finalizer de recursos, não remove os workloads. Não force finalizers nem exclua o namespace inteiro como atalho.

1. Remova os Jobs de aceite se ainda existirem. No Argo local, remova primeiro os dois coletores (incluindo o scraper do Argo CD local), depois as duas Applications de runtime. Remova `uat-otel-gateway-network` e confirme que o Service NodePort sumiu; não há balanceador de ingestão. Depois retire `uat-otel-gateway` e confira os Pods e Services restantes no Management e no Non-PCI.
2. No Argo do Hub, remova `uat-loki` e `uat-tempo` após parar a ingestão. Confirme a remoção de StatefulSets, Pods e Services antes de retirar a stack de identidades `entity-a-uat-observability-identity` ou mexer nos buckets.
3. Com a pipeline do Hub ainda ativa, confira os dois buckets de **telemetria** antes de qualquer remoção de dados. O destroy não esvazia buckets automaticamente. Só faça limpeza do conteúdo do próprio ensaio após revisar o que será apagado. Peça o destroy explícito de `entity-a-uat-observability` no IaCStack e aprove o plano de destruição. Esse passo remove AMP, buckets vazios, regras do NodePort e parâmetros SSM sem tocar Faturas ou state do Terraform.
4. Só siga com [o teardown UAT](teardown-uat.md) depois de confirmar que não há dependências de observabilidade no VPC/EKS. Grafana, PrivateLink do Hub e telemetria de PCI não fazem parte desta etapa.
