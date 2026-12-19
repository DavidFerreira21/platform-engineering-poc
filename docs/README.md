# Documentação da POC

[← Início](../README.md) · [Estado e próximos aceites](learning-roadmap.md#estado-da-poc)

A POC tem duas leituras complementares: a **arquitetura de plataforma** explica papéis, contratos e fluxos; a **infraestrutura AWS** mostra onde cada peça roda e por onde passa o tráfego. Os labs ensinam a reproduzir o recorte UAT. O roteiro separa o que já foi observado do que ainda precisa de aceite.

## Entender a arquitetura

| Quero entender… | Onde começar |
| --- | --- |
| Quem oferece, quem decide e quem consome | [Arquitetura de plataforma](architecture.md) e [personas e ownership](adr/0007-personas-and-developer-experience.md) |
| Contas, VPCs, clusters, buckets e conexões | [Infraestrutura AWS: Hub, Spoke UAT e rede](infrastructure/README.md) |
| Como Terraform, YAML e inputs se encaixam | [Padrão Terraform da POC](../foundation/terraform-pattern.md) |
| Como uma solicitação vira infraestrutura | [Fluxo do IaC Stack](flows/iacstack.md) e [contrato de execução](flows/iacstack-execution-contract.md) |
| Como GitOps entrega recursos e apps | [GitOps](flows/gitops.md) e [Bridge entre Terraform, SSM e ESO](flows/gitops-bridge.md) |
| Como domínios recebem recursos e separam PCI e Non-PCI | [Domínios na Experience Layer](experience-domains.md) |
| Como métricas, logs e traces circulam | [Fluxo de observabilidade](flows/observability.md) |

[Fundamentos de Engenharia de Plataforma](fundamentos/README.md) · [Decisões arquiteturais (ADRs)](adr/README.md)

## Executar os labs

Comece pelos [pré-requisitos](../labs/apoio/pre-requisitos.md), depois use o [índice dos labs](../labs/README.md) na ordem. O [roteiro](learning-roadmap.md) liga cada fase a um resultado observável e aponta o que ainda não foi validado.

A trilha monta Hub, Spoke UAT e as aplicações de teste. A [consulta central no Grafana](../labs/26d-hub-grafana.md) é uma etapa separada. Antes de usar a AWS, confira conta, região, custo e autorização; para conferir a estrutura local sem provisionar, use `make check-labs` e os [testes do repositório](../tests/README.md).

O [exercício local do Backstage](../experience-layer/backstage/README.md) é opcional e gera somente uma prévia de S3 privado, sem acesso à AWS.

## Operar ou desmontar

- [Guias de apoio e diagnóstico](../labs/apoio/README.md): acesso, consultas e verificações manuais.
- [Aceite da observabilidade na UAT](../labs/apoio/observability-uat.md): exemplos de sinais e evidências.
- [Desmontar a Spoke UAT](../labs/apoio/teardown-uat.md) e [desmontar o Hub](../workflow-plane/argocd/hub/teardown.md): ordem, fronteiras e o que deve ser preservado.

## Encontrar o código

Use o [mapa do monorepo](repository-structure.md) para localizar módulos Terraform, intenções do Data Plane, charts Helm, políticas OPA e workflows. O mapa indica também onde ficam as configurações que ligam um componente ao outro.
