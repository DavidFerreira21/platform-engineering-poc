# Identidade temporária e backend do Terraform Executor

A Etapa 01 associa a role `TerraformClient` da Plataforma à ServiceAccount `argo-workflows/iacstack-executor` por EKS Pod Identity. A Client lê e grava state, lockfile e artifacts no S3 da Plataforma e pode assumir as roles `TerraformClient` dos destinos e a `TerraformExecution-platform-hub` local. O bucket central é preparado fora do lifecycle da Foundation.

## Caminho da execução

| Destino | Credenciais do provider AWS |
| --- | --- |
| Plataforma | Client da Plataforma → Execution da Plataforma |
| UAT | Client da Plataforma → Client da UAT → Execution da UAT |

A Client do destino pode assumir apenas a Execution da própria conta. As trusts permitem `sts:TagSession` nos saltos para propagar as tags transitivas da Pod Identity. As raízes AWS usam o profile temporário da pipeline com renovação pelo SDK. Backend e artifacts continuam com as credenciais de origem. O Simulator usa o provider Kubernetes. [Resolvedor](../../../workflow-plane/argo-workflows/iacstack/resolve-target.py) · [Perfis IAM com AssumeRole](https://docs.aws.amazon.com/sdkref/latest/guide/feature-assume-role-credentials.html) · [Tags da Pod Identity](https://docs.aws.amazon.com/eks/latest/userguide/pod-id-abac.html)

A Execution da Plataforma nasce com trust na Client local. Antes de cadastrar um workload AWS para a própria Plataforma, preparar a policy de execução conforme os recursos autorizados. A trilha base cria o Hub com a sessão do operador; o Simulator é um exercício opcional.

## Onboarding de uma conta

Reutilizar as roles de destino e declarar conta, região, contexto e stacks permitidas no cadastro da pipeline. Em contas novas, preparar IAM fora do ciclo do lab. O Lab 5 instala o RBAC de claim uma vez, em `platform-system`, para a ServiceAccount do executor. A admissão continua restringindo a gravação ao claim autorizado e vigente. Os Pods que compartilham a ServiceAccount compartilham a leitura dos IaCStacks desse namespace. [Cadastro](../../config/common.yaml) · [Perfil AWS](../../../workflow-plane/argo-workflows/iacstack/aws-spoke.json) · [Pré-requisitos UAT](../../../labs/09-14-uat-spoke-foundation.md#pré-requisitos-para-a-spoke-foundation)

O primeiro apply da spoke depende de identidade, binding, política e aprovação verificados. O primeiro Workflow da Spoke Foundation confere a identidade efetiva da Execution antes do plan. As raízes Spoke Foundation e EKS gerenciam os parâmetros do GitOps Bridge no SSM da conta escolhida. [Contrato de execução](../../../docs/flows/iacstack-execution-contract.md)
