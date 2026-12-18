# 🧩 Control Plane

O **Kubernetes API Server** é a API da plataforma para produtos técnicos Kubernetes-native. O **IaC Stack** é o contrato ativo para provisionamento Terraform, com execução central no Hub.

| Conceito | Forma na POC |
| :--- | :--- |
| Entity | Registro de organização no Git |
| Environment | Registro YAML de UAT/PROD e conta/região AWS, não CRD |
| Domain | Registro lógico de ownership/consumo, não XRD |
| `ObjectStorage` | Oferta futura via módulo Terraform e perfil governado do IaCStack |
| `Database` | Oferta futura: **Aurora PostgreSQL**, dependente de conta UAT autorizada, VPC e controle de custo |
| `Messaging`, `ComputeInstance` | Capabilities posteriores |

O Argo CD central sincroniza os CRs `IaCStack` com a API do Hub. O controller coordena os Workflows de Foundation e Entity Core. A pipeline resolve e valida destino e IAM pelo cadastro de entidade e ambiente. No [Lab 22](../labs/22-uat-faturas.md), os charts e valores ficam no Git. O Argo CD do Management renderiza o Helm e mantém os objetos Kubernetes das aplicações nos destinos autorizados; isso não passa pela API de infraestrutura deste Control Plane.

## IaCStack

O Control Plane publica o CRD `IaCStack` na Etapa 03. Na Etapa 04, instala o controller que valida a intenção declarada, seleciona a integração cadastrada e mantém no máximo um Workflow ativo por CR. A autorização operacional é habilitada por padrão e pode ser desabilitada por integração compatível. A pipeline de referência resolve Git, contexto e state; outras integrações podem implementar suas próprias etapas. Cada tentativa é representada por um Workflow, e o controller atualiza o status do CR a partir dos outputs tipados. O controller também disponibiliza logs JSON, Events e métricas de saúde por CR, sem depender de uma stack externa de observabilidade. O exercício opcional do Simulator comprova o fluxo no Simulator. [Fluxo do IaCStack](../docs/flows/iacstack.md) · [Guia do Simulator](../labs/apoio/iacstack-simulator.md)

A Etapa 13 aplica a stack IAM da UAT; Network e EKS seguem nas Etapas 14–15, com plano governado e aprovação humana. As Etapas 28 e 29 validam drift e reconciliação por políticas na AWS. [Roadmap](../docs/learning-roadmap.md) · [ADR-0006](../docs/adr/0006-terraformrun-and-application-ci.md)

Crossplane permanece como evolução futura e não faz parte da instalação ativa. [Proposta adiada](../docs/adr/0012-crossplane-application-api.md)

[← Início](../README.md) · [Arquitetura](../docs/architecture.md)
