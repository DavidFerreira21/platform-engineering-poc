# Etapa 26c — Gateway e coletores da Spoke UAT

## Objetivo

Entregar pelo **Argo local** o Gateway no Management e os coletores no Management e no Non-PCI. Cada cluster envia métricas direto pro AMP; logs e traces cruzam o Gateway e chegam ao Loki e ao Tempo.

## O que será feito

O Argo CD do Hub mantém a configuração do Argo local e habilita as métricas dele. O Argo local é dono dos manifests OTel. A identidade do operador prepara apenas permissões, entradas dos AppProjects e os Secrets temporários de mTLS; não há chaves no Git ou no Bridge.

O Management usa o Service interno do Gateway. O Non-PCI usa um **NLB privado** do EKS Auto Mode, criado por uma Application Helm do Argo local com sub-redes e CIDRs verificados. O TCP preserva o TLS até o Gateway, que exige um certificado de cliente. O endpoint do AMP sai do SSM, e o endereço do NLB vem do Service verificado no ELBv2. Ambos entram nos ConfigMaps dos coletores via Argo. O NLB gera custo enquanto existir.

### Sincronizar ingestão

O bloco primeiro prepara o Argo local e as identidades mTLS. Depois publica o Gateway e seu endpoint privado. Só então os coletores recebem os destinos e são sincronizados.

<!-- make:up -->
```bash
source labs/uat.sh
source labs/workload-private.sh
source labs/observability-uat.sh
source labs/observability-tls.sh
uat_connect 26c
uat_ready entity-a-uat-observability
obs_context
hub -n argocd wait application/uat-loki application/uat-tempo \
  --for='jsonpath={.status.health.status}=Healthy' --timeout=5m
obs_enable_management
uat_application uat-argocd 10.17.0
hub -n argocd wait application/uat-argocd --for='jsonpath={.status.health.status}=Healthy' --timeout=10m
obs_local_projects
obs_tls_bootstrap
obs_apply_local gateway
if ! obs_apply_local gateway-network; then
  echo 'O endpoint privado não ficou pronto. Confira os eventos do Service e o erro ELBv2 antes de retomar a 26c.' >&2
  uat_management -n observability describe service otel-gateway-private >&2 || true
  exit 1
fi
obs_gateway="$(obs_nlb_endpoint)"
obs_apply_local management-runtime
obs_apply_local nonpci-runtime
obs_apply_local management-collector
obs_apply_local nonpci-collector
```

## Resultado esperado

No Argo local, as Applications de OTel ficam `Synced` e `Healthy`. Isso não é o aceite ponta a ponta: siga a [checagem dos sinais e o teardown](apoio/observability-uat.md). Faturas/PCI, PROD, Grafana e a leitura via PrivateLink ficam fora desta etapa.
