# Etapa 26b — Loki e Tempo no Management da UAT

## Objetivo

Instalar os backends de logs e traces no Management EKS, pelo **Argo CD do Hub**, sem Grafana nem endpoints públicos.

## O que será feito

Os charts oficiais instalam Loki e Tempo em modo monolítico para o lab. O operador prepara o namespace, o RBAC e as Pod Identities dedicadas na conta UAT, seguindo o mesmo bootstrap usado nos outros labs. Essa credencial não é carregada pela pipeline Terraform. A mesma role de escrita no AMP atende os coletores do Management, PCI e Non-PCI via Pod Identity. Em uma UAT existente, repita a 26b para incluir a associação PCI. O Argo entrega os workloads e recebe por valores Helm somente os nomes dos buckets que o Bridge publicou.

### Sincronizar os backends

Após aplicar o RoleBinding no Management, `obs_enable_management` inclui `observability` no cadastro do Hub e preserva os namespaces do Argo e do ESO. O bloco confere o AMP e os buckets, prepara as identidades e espera as duas Applications ficarem saudáveis.

<!-- make:up -->
```bash
source labs/uat.sh
source labs/workload-private.sh
source labs/observability-uat.sh
uat_connect 26b
uat_ready contoso-bank-uat-observability
obs_context
obs_enable_management
obs_install_identities
obs_hub_backend uat-loki
obs_hub_backend uat-tempo
```

## Resultado esperado

Loki e Tempo estão `Synced` e `Healthy` no Argo CD do Hub. Seus Services ficam privados no Management; siga para [Gateway e coletores](26c-uat-observability-otel.md).
