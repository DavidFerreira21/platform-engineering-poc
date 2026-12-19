# Etapa 26a — Base AWS da observabilidade UAT

## Objetivo

Criar na conta UAT um workspace **Amazon Managed Service for Prometheus (AMP)** e dois buckets privados: um para Loki e outro para Tempo. Essa infraestrutura não usa o bucket de Faturas.

## O que será feito

O Argo CD do Hub sincroniza o IaCStack no namespace `contoso-bank-uat`. O Terraform roda pela pipeline central, com state próprio, OPA e plano sujeito a aprovação. O GitOps Bridge publica no SSM o ID e endpoint do AMP, os nomes dos buckets e a região. Nenhuma credencial passa pelo Bridge.

Conclua antes a trilha da UAT. O `make all` executa esta etapa depois da aplicação. A mesma stack limita o NodePort do Gateway às sub-redes PCI e Non-PCI da UAT. A ingestão, a consulta e o armazenamento podem gerar custos. Revise conta, região e plano.

### Provisionar

`uat_ready` confere o EKS na revisão publicada. O IaCStack cria um Workflow para o plano. Antes de aprovar, confira a conta UAT, os buckets distintos de Loki e Tempo, os metadados do Bridge e as seis regras TCP 30417. Na atualização de uma UAT com Non-PCI ativo, espere apenas três novas regras com chaves `pci-0` a `pci-2`. A origem permitida é o conjunto das sub-redes privadas PCI e Non-PCI e o destino é o security group do Management. Se houver `Deny`, consulte o [diagnóstico da política](apoio/observability-uat.md#diagnóstico-da-etapa-26a). A 26b depende da conclusão desta etapa.

<!-- make:up -->
```bash
source labs/uat.sh
source labs/workload-private.sh
source labs/observability-uat.sh
uat_connect 26a
uat_ready contoso-bank-uat-eks
uat_application contoso-bank-uat-observability
uat_wait contoso-bank-uat-observability
obs_context
```

## Resultado esperado

O workspace do AMP está ativo e os dois buckets têm seus nomes publicados no SSM. Siga para [Loki e Tempo no Management](26b-uat-observability-backends.md).
