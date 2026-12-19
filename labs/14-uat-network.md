# Etapa 14 — Rede da Spoke UAT

## Objetivo

Criar a rede da UAT sem criar roles ou clusters. O GitOps Bridge publica os IDs que o EKS e as ofertas vão consumir.

## O que será feito

A [intenção de rede](../data-plane/contoso-bank/core-infrastructure/uat/network/stack.yaml) usa os [valores UAT](../foundation/config/contoso-bank/uat/network.yaml) e a [raiz Network](../foundation/stacks/network/main.tf). A VPC tem quatro grupos privados, com três sub-redes cada: Management, PCI, Non-PCI e Database. A UAT tem também uma subnet pública para o NAT e três sub-redes públicas dedicadas aos ALBs, uma por AZ. Nenhuma delas atribui IP público automaticamente a nodes ou pods; os ALBs só são criados no [passo opcional de publicação](apoio/spoke-apps-alb.md).

- `uat_connect` confirma o destino e `uat_ready` confere a etapa IAM na mesma revisão.
- `uat_application` entrega a intenção no Hub. Revise VPC, CIDRs, NAT e custos no plano, aprove no Argo Workflows e aguarde `uat_wait`.

<!-- make:up -->
```bash
source labs/uat.sh
uat_connect 14
uat_ready contoso-bank-uat-iam
uat_application contoso-bank-uat-network
uat_wait contoso-bank-uat-network
```

## Resultado esperado

A stack de rede fica `Ready` e publica o ID da VPC e quatro listas de sub-redes privadas, além de `public-lb-subnet-ids`, no prefixo `network/`. A rede pode ser conferida no [procedimento manual](apoio/rede-management-uat.md); então siga para o [Lab 15](15-uat-eks.md).
