# Etapa 15 — EKS PCI e Non-PCI

## Objetivo

Provisionar os dois clusters privados sem aplicações, Argo CD ou ESO nos workloads.

## O que será feito

A Foundation já preparou a rede; agora uma segunda intenção cria os EKS de workload usando as subnets publicadas no SSM.

- `uat_connect` aponta para a UAT e `uat_ready` garante que a Foundation está pronta.
- `uat_application` entrega a intenção ao Hub. Enquanto `uat_wait` aguarda, revise e aprove o segundo plano no Argo Workflows.
- Depois do apply, o loop compara as subnets de cada EKS com as do SSM e confere que as duas APIs são privadas.

<!-- make:up -->
```bash
source labs/uat.sh
uat_connect 15
uat_ready entity-a-uat-spoke-foundation
uat_application entity-a-uat-eks
uat_wait entity-a-uat-eks
for profile in pci nonpci; do
  ids="$(uat ssm get-parameter --name "/platform/entity-a/uat/spoke-foundation/web-$profile-subnet-ids" --query Parameter.Value --output text)"
  uat eks describe-cluster --name "entity-a-uat-$profile" --output json |
    jq -e --arg ids "$ids" '.cluster.status == "ACTIVE" and
      (.cluster.resourcesVpcConfig | .endpointPrivateAccess and (.endpointPublicAccess | not)
      and (.subnetIds | sort) == ($ids | split(",") | sort))'
done
```

## Por que fizemos assim

A [intenção IaCStack](../data-plane/entity-a/core-infrastructure/uat/eks/stack.yaml) fica no Data Plane. A [Application que a sincroniza](../workflow-plane/argocd/hub/catalog/spoke-uat/entity-a-uat-eks.yaml) fica no catálogo do Hub.

O segundo state consome a rede do primeiro e prepara o RBAC do Management já ativo. O provider Kubernetes usa o endpoint público do Management do lab e o profile temporário da Execution. Essa role tem acesso administrativo ao Management durante o ciclo da Foundation. O Argo CD central recebe acesso aos dois namespaces de add-ons e à gestão de CRDs, sem acesso aos EKS de workload.

## Resultado esperado

PCI e Non-PCI ficam `ACTIVE`, com acesso privado nas subnets esperadas. Não instalamos aplicações nesses clusters. O [Lab 16](16-uat-management.md) prepara os add-ons no Management.

## O que observar

Para conferir os grupos de sub-redes e o Management, siga a [validação manual da Foundation](apoio/rede-management-uat.md). Conferir os custos dos dois EKS e o RBAC no plano. O perfil PCI permanece sem dados e workloads até validar o isolamento. Seguir para a [Etapa 16](16-uat-management.md).
