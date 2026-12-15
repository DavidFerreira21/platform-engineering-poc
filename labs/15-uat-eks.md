# Etapa 15 — EKS PCI e Non-PCI

## Objetivo

Provisionar os dois clusters privados sem aplicações, Argo CD ou ESO nos workloads.

## O que será feito

Usar o IaCStack dependente da Foundation. Revisar o segundo plano e aprovar no Argo Workflows.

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

O segundo state consome a rede do primeiro e prepara o RBAC do Management já ativo. O provider Kubernetes usa o endpoint público do Management do lab e o profile temporário da Execution. Essa role tem acesso administrativo ao Management durante o ciclo da Foundation. O Argo CD central recebe acesso aos dois namespaces de add-ons e à gestão de CRDs, sem acesso aos EKS de workload.

## O que observar

Para conferir os grupos de sub-redes e o Management, siga a [validação manual da Foundation](apoio/rede-management-uat.md). Conferir os custos dos dois EKS e o RBAC no plano. O perfil PCI permanece sem dados e workloads até validar o isolamento. Seguir para a [Etapa 16](16-uat-management.md).
