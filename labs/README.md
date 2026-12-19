# Laboratórios de execução

Na raiz do repositório, siga os [pré-requisitos](apoio/pre-requisitos.md). Os guias abaixo são a trilha de montagem, na ordem do Make.

## Recomeçar depois da desmontagem

Antes de executar `make all`, use um checkout limpo da `main` publicada e confira o [cadastro e os pré-requisitos](apoio/pre-requisitos.md). Se a limpeza incluiu os dois buckets de state, refaça a [preparação dos backends](apoio/pre-requisitos.md#4-preparar-os-buckets-uma-única-vez) com versionamento, proteção e retenção dos artefatos. A Etapa 01 verifica os buckets antes do primeiro plano. Confira também as [roles de bootstrap da UAT](../foundation/iam/executor/README.md#bootstrap-único-da-uat-pela-aws-cli).

Na raiz do repositório, os comandos abaixo conferem o ambiente, a imagem, os blocos dos guias e a ordem de execução sem provisionar recursos.

```bash
make preflight
make check-faturas-image
make check-labs
make -n all
```

A montagem real exige uma sessão AWS válida, aprovação do plano do Hub e revisão dos planos no Argo Workflows. A interface pública do Argo entra na sequência. A publicação de Faturas e Ping por ALB continua opcional. Ao concluir, confira os [sinais do Management, PCI e Non-PCI](apoio/observability-uat.md).

## Hub — `make up`

| Alvo | O que instala |
| --- | --- |
| `make up-01` | [Bootstrap do Hub EKS e Argo CD central](01-platform-management-cluster.md) |
| `make up-02` | [Argo Workflows](02-argo-workflows.md) |
| `make up-03` | [API do IaC Stack](03-iacstack-crd.md) |
| `make up-04` | [Runtime do IaC Stack](04-iacstack-runtime.md) |

## UAT — `make uat`

| Alvo | O que instala |
| --- | --- |
| `make up-13` | [IAM de runtime da Spoke](13-uat-iam.md) |
| `make up-14` | [Rede da Spoke](14-uat-network.md) |
| `make up-15` | [EKS Management, PCI e Non-PCI](15-uat-eks.md) |
| `make up-16` | [Argo CD local e ESO](16-uat-management.md) |
| `make up-17` | [SecretStore e ExternalSecret do GitOps Bridge](17-uat-bridge.md) |

Depois da Etapa 04, o `make all` executa [`make argo-ui`](apoio/argo-workflows-alb.md) e exibe a URL HTTPS antes da Etapa 13. O login fica exposto à internet e há cobrança pelo ALB e pelos IPv4 públicos. Confira a impressão SHA-256 antes de inserir o [Bearer temporário](apoio/argo-workflows.md#3-acessar-a-interface-web). Para montar só o Hub com acesso local, use `make up`.

`make all` confere o pull público e executa Hub, UAT, S3, Aurora, Faturas e Ping, e observabilidade da Spoke UAT. Cada plano com mudanças exige aprovação. Validação detalhada da rede e dos clusters fica em [Apoio](apoio/rede-management-uat.md).

## Domínio Faturas: infraestrutura e aplicação

| Alvo | O que instala |
| --- | --- |
| `make up-20` | [Bucket privado da Cartões e Faturas](20-uat-object-storage.md) |
| `make up-21` | [Aurora PostgreSQL da Cartões e Faturas](21-uat-database.md) |
| `make up-22` ou `make faturas` | [Helm e Argo CD: Faturas no PCI e Ping no Non-PCI](22-uat-faturas.md) |
| `make apps-ui` (opcional) | [Abrir Faturas e Ping no navegador por ALB](apoio/spoke-apps-alb.md) |

`make app-infra` executa 20–21 sem implantar o app. As três etapas entram no `make all`. No Lab 22, o Argo CD local entrega os charts Helm de aplicação. Crossplane fica fora da montagem atual. O Aurora cobra enquanto está ativo; aprove os planos apenas na conta UAT descartável.

## Observabilidade da UAT

O `make all` chama `make observability-uat` depois da Etapa 22. Em uma UAT já montada na mesma revisão, esse alvo executa só as três etapas abaixo. Para retomar após uma falha, execute a etapa pendente e as seguintes. Por exemplo, com o AMP e os buckets prontos, use `make up-26b up-26c`.

| Alvo | Responsável pela entrega | Sinal de prontidão |
|---|---|---|
| [`make up-26a`](26a-uat-observability-infra.md) | IaCStack e Terraform via Argo Workflows | Após aprovação do plano, AMP ativo, dois buckets privados e cinco parâmetros no SSM |
| [`make up-26b`](26b-uat-observability-backends.md) | Argo CD do Hub | Loki e Tempo saudáveis no Management |
| [`make up-26c`](26c-uat-observability-otel.md) | Argo CD local | Gateway e coleta de métricas do Argo no Management, coletores no Management, PCI e Non-PCI |

O [aceite dos sinais](apoio/observability-uat.md) usa dados sintéticos após a instalação. Grafana e consulta central pelo Hub ficam fora do recorte. A ingestão, o armazenamento e a computação geram custos.

A consulta central é **opt-in**, sem alterar `make all`: [26d — Grafana e AMP](26d-hub-grafana.md) → [26e — consulta privada, Ping Pong e Faturas](26e-hub-private-observability.md).

## Como ler e reproduzir uma etapa

Cada guia começa com **Objetivo** e **O que será feito**. Antes de cada bloco, o guia explica o que o comando faz e por quê. O **Resultado esperado** diz o que deve aparecer e qual etapa vem depois.

Execute os blocos marcados `<!-- make:up -->` na ordem do guia, no mesmo terminal, ou use o alvo correspondente. Eles são a fonte do Makefile. Os waits de prontidão protegem a próxima instalação; os testes exploratórios não fazem parte da subida.

`make show-steps` exibe os comandos e `make check-labs` verifica a sintaxe, ambos sem provisionar. `make status` consulta o Hub existente. Use a revisão publicada, confira conta, região, custo e aprovação. O Make não destrói nem migra state.

## Apoio, testes e referências

- [Índice de apoio](apoio/README.md): pré-requisitos, primeiro sync, testes manuais, Simulator e diagnóstico.
- [Teardown](../workflow-plane/argocd/hub/teardown.md): desmontagem planejada, na ordem inversa.
- [Roteiro](../docs/learning-roadmap.md) e [arquitetura](../docs/architecture.md).
- [Experimento de Crossplane para AWS (histórico)](historico/07-crossplane-core.md): fora da trilha atual.
