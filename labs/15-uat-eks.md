# Etapa 15 — EKS da Spoke UAT

## Objetivo

Criar os três clusters da UAT: Management, PCI e Non-PCI, sem implantar aplicações de negócio.

## O que será feito

A [intenção IaCStack](../data-plane/contoso-bank/core-infrastructure/uat/eks/stack.yaml) consome as roles e IDs de rede publicados no Parameter Store por IAM e Network. O Management mantém a exceção documentada de API pública para o lab descartável; as APIs de PCI e Non-PCI continuam privadas.

- `uat_ready` confere as duas dependências na revisão atual. `uat_application` envia a intenção ao Hub.
- Revise os clusters e seus custos no plano, aprove no Argo Workflows e aguarde `uat_wait`.

<!-- make:up -->
```bash
source labs/uat.sh
uat_connect 15
uat_ready contoso-bank-uat-iam
uat_ready contoso-bank-uat-network
uat_application contoso-bank-uat-eks
uat_wait contoso-bank-uat-eks
```

## Workers do laboratório

O perfil da spoke mantém o NodePool gerenciado `system` para componentes críticos e prepara um [NodePool de aplicações](../foundation/stacks/eks/manifests/small-nodepool.yaml) com instâncias pequenas AMD64. O [Lab 16](16-uat-management.md) instala esse pool no Management. Antes do primeiro workload no Non-PCI, instale a mesma definição pelo caminho privado autorizado do cluster. O PCI permanece sem aplicação e sem mudança na sua API privada. O pool `system` da AWS não é limitado à família T3. [Instâncias compatíveis com EKS Auto Mode](https://docs.aws.amazon.com/eks/latest/userguide/automode-learn-instances.html).

## Resultado esperado

A stack fica `Ready` e publica nomes e endpoints no prefixo `eks/`. Os três EKS ficam ativos; o aceite detalhado de rede e APIs está no [guia de apoio](apoio/rede-management-uat.md). O [Lab 16](16-uat-management.md) prepara o Management e os add-ons.
