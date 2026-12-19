# Apoio aos laboratórios

Estes guias são consultados quando necessário e não fazem parte de `make up`, `make uat` ou `make all`. Alguns exercícios criam recursos de teste: confira o escopo e limpe-os conforme o guia.

| Preciso de… | Procedimento |
| --- | --- |
| Preparar estação, contas, profiles e buckets | [Pré-requisitos](pre-requisitos.md) |
| Conferir o Hub e validar Argo CD | [Contexto do Hub](hub.md) · [Primeiro sync manual](primeiro-sync-argo-cd.md) |
| Abrir o Argo Workflows | [Acesso local e diagnóstico](argo-workflows.md) · [ALB público do `make all` com custo](argo-workflows-alb.md) |
| Conferir a API, runtime e relatórios | [API](iacstack-api.md) · [Runtime](iacstack-runtime.md) · [Testes manuais no EKS](testes-eks.md) |
| Exercitar plan, OPA, aprovação e drift | [Simulator](iacstack-simulator.md) · [Demo opt-in de EC2 na AWS](iacstack-ec2-demo.md) |
| Conferir rede e EKS da Spoke | [Rede e Management](rede-management-uat.md) · [Checklist da Foundation](testes-eks.md#fundação-da-uat) |

[← Trilha de execução](../README.md)

[Desmontar a UAT na ordem inversa](teardown-uat.md).

- [Publicação HTTPS de Faturas e Ping por ALB](spoke-apps-alb.md) (opcional, com custo).

- [Conferir valores do GitOps Bridge](bridge-values.md): compare SSM e os metadados materializados no Management sem imprimir valores.
