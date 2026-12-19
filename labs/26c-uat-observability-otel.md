# Etapa 26c — Gateway e coletores da Spoke UAT

## Objetivo

Entregar pelo **Argo local** o Gateway no Management e os coletores no Management, no PCI e no Non-PCI. Cada cluster envia métricas direto pro AMP; logs e traces cruzam o Gateway e chegam ao Loki e ao Tempo.

## O que será feito

O Argo CD do Hub mantém a configuração do Argo local e habilita as métricas dele. O Argo local é dono dos manifests OTel. A identidade do operador prepara apenas permissões e entradas dos AppProjects.

O Management usa o Service interno do Gateway. PCI e Non-PCI usam um **NodePort privado** (TCP 30417) no nó que hospeda o Gateway, na mesma VPC. O Terraform libera somente as três sub-redes de cada grupo de workloads no security group do Management. O Gateway recebe OTLP/gRPC sem TLS e sem autenticação do produtor, apenas neste lab descartável com sinais fictícios. Não há ALB, NLB, DNS novo nem certificados para distribuir. A etapa confirma o IP do nó no inventário de sub-redes Management e entrega o destino ao coletor via Argo. Se o nó for substituído, rode `make up-26c` novamente para atualizar o destino e reconciliar os coletores.

### Sincronizar ingestão

O bloco primeiro prepara o Argo local. Depois publica o Gateway e seu endpoint privado. Só então os coletores recebem os destinos e são sincronizados. Os comandos finais conferem os rollouts nos três clusters antes de encerrar o Make.

<!-- make:up -->
```bash
source labs/uat.sh
source labs/workload-private.sh
source labs/argocd-local.sh
source labs/observability-uat.sh
uat_connect 26c
uat_ready contoso-bank-uat-observability
obs_context
hub -n argocd wait application/uat-loki application/uat-tempo \
  --for='jsonpath={.status.health.status}=Healthy' --timeout=5m
obs_enable_management
uat_application uat-argocd 10.17.0
hub -n argocd wait application/uat-argocd --for='jsonpath={.status.health.status}=Healthy' --timeout=10m
obs_local_projects
obs_apply_local gateway
obs_apply_local gateway-network
uat_management -n observability rollout status deployment/otel-gateway --timeout=3m
obs_gateway="$(obs_nodeport_endpoint)"
obs_apply_local management-runtime
obs_apply_local nonpci-runtime
obs_apply_local pci-runtime
obs_apply_local management-collector
obs_apply_local nonpci-collector
obs_apply_local pci-collector
uat_management -n observability rollout status deployment/otel-argo-metrics --timeout=5m
uat_management -n observability rollout status daemonset/otel-collector --timeout=5m
uat_workload_kubectl nonpci -n observability rollout status daemonset/otel-collector --timeout=5m
uat_workload_kubectl pci -n observability rollout status daemonset/otel-collector --timeout=5m
```

## Resultado esperado

No Argo local, as Applications de OTel ficam `Synced` e `Healthy`. Isso não é o aceite ponta a ponta: siga a [checagem dos sinais e o teardown](apoio/observability-uat.md). No PCI, o coletor acompanha os acessos GET a `/health` e `/ready` do contêiner Faturas e os marcadores sintéticos. O filtro não garante isolamento de dados. PROD, Grafana e a leitura via PrivateLink ficam fora desta etapa.
