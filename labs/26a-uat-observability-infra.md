# Etapa 26a — Base AWS da observabilidade UAT

## Objetivo

Criar na conta UAT um workspace **Amazon Managed Service for Prometheus (AMP)** e dois buckets privados: um para Loki e outro para Tempo. Essa infraestrutura não usa o bucket de Faturas.

## O que será feito

O Argo CD do Hub sincroniza o IaCStack no namespace `contoso-bank-uat`. O Terraform roda pela pipeline central, com state próprio, OPA e plano sujeito a aprovação. O GitOps Bridge publica no SSM o ID e endpoint do AMP, os nomes dos buckets e a região. Nenhuma credencial passa pelo Bridge.

Conclua antes a trilha da UAT. O `make all` executa esta etapa depois da aplicação. A mesma stack limita o NodePort do Gateway às sub-redes Non-PCI da UAT. O workspace, a ingestão e o armazenamento podem gerar custos. Revise conta, região e plano.

### Provisionar

`uat_ready` confere o EKS na revisão publicada. A etapa só prossegue depois de aprovar o plano e confirmar que o IaCStack terminou.

<!-- make:up -->
```bash
source labs/uat.sh
source labs/workload-private.sh
source labs/observability-uat.sh
uat_connect 26a
uat_ready entity-a-uat-eks
uat_application entity-a-uat-observability
uat_wait entity-a-uat-observability
obs_context
```

## Resultado esperado

O workspace do AMP está ativo e os dois buckets têm seus nomes publicados no SSM. Siga para [Loki e Tempo no Management](26b-uat-observability-backends.md).
