# Guias das etapas

O lab usa o **Hub EKS Auto Mode**. As etapas seguem a ordem de dependências do roteiro. A coluna de disponibilidade indica se o guia já traz comandos ou descreve a entrega prevista. [Estado da POC e evidências](../docs/learning-roadmap.md#estado-da-poc)

| Etapa | Guia | Disponibilidade |
| :--- | :--- | :--- |
| **00** | [Documentação e monorepo](../docs/repository-structure.md) | Referência da estrutura |
| **01** | [Bootstrap do Hub EKS Auto Mode](01-platform-management-cluster.md) | Workload de teste validado; novo bootstrap Argo CD pendente de aceite |
| **02** | [Primeiro sync no Argo CD gerenciado](02-argocd-central.md) | Primeiro sync comprovado na revisão anterior; novo modelo pendente de aceite |
| **03** | [Argo Workflows](03-argo-workflows.md) | Smoke test com Helm CLI validado; instalação via Argo CD pendente de aceite |
| **04** | [API do IaCStack via GitOps](04-iacstack-crd.md) | CRD validado anteriormente; novo sync GitOps e testes de schema pendentes de aceite |
| **05** | [Controller e pipeline do IaCStack](05-iacstack-runtime.md) | Runtime anterior validado; novo sync GitOps pendente de aceite |
| **06** | [Simulator do IaCStack de ponta a ponta](06-iacstack-simulator.md) | Primeiro apply anterior validado; novo fluxo GitOps pendente de aceite |
| **07** | [Crossplane Core e smoke test](07-crossplane-core.md) | Core e API anteriores validados; novo sync GitOps pendente de aceite |
| **08** | [Crossplane de ponta a ponta](08-crossplane-gitops.md) | XR e drift anteriores validados; novo aceite e prune pendentes |

| **09–14** | [Foundation da spoke UAT via GitOps](09-14-uat-spoke-foundation.md) | Bootstrap IAM, Network e Management EKS; implementação pendente de aceite AWS |

A instalação completa do Crossplane pelo catálogo e os cenários restantes do Simulator seguem com aceites próprios. As etapas seguintes estão no [roteiro](../docs/learning-roadmap.md).

> **Nota histórica.** Os primeiros testes do Control Plane e do Workflow Plane foram feitos em `kind`. Quem quiser repetir o ensaio em um cluster local pode adaptar os manifests por conta própria.

Antes do Lab 01, seguir o [guia de pré-requisitos WSL e configuração do ambiente](00-prerequisites.md).

## Como ler e reproduzir uma etapa

Cada guia parte do estado alcançado pela etapa anterior. **Objetivo** e **O que será feito** delimitam a entrega. **Por que fizemos assim** explica as decisões. **O que observar** liga a configuração instalada ao resultado.

Os guias apresentam os comandos em sequência, com descoberta automática de valores e manifests versionados. O provisionamento não depende de Makefile. O Makefile executa exatamente os blocos Bash marcados com `<!-- make:up -->` nos guias, em ordem; os demais blocos são exercícios manuais.

Na raiz do repositório, execute os blocos de cada etapa no mesmo terminal. O primeiro bloco de conexão consulta o ARN com `aws eks describe-cluster`. Os comandos de Kubernetes usam esse ARN como contexto. Em outro terminal, repita as linhas que definem `region`, `hub_arn` e, para registrar uma Application, `revision`. Nos Labs 02–08, o preflight inicial confere o checkout publicado, a conta e as dependências já instaladas.

- **Observar.** Use consultas, eventos e logs para conferir as dependências e os sinais do sistema.
- **Sincronizar.** Confira a revisão e o destino antes do cadastro; a Application sincroniza automaticamente e aguarda prontidão. Prune é manual. Reutilize os manifests canônicos dos blocos.
- **Executar.** Aplique a validação sobre os componentes instalados. Limpe os recursos do teste quando aplicável e preserve a base compartilhada.

## Instalação rápida com Makefile

Sem parâmetros, o lab usa a release oficial fixada na POC. Para instalar
uma candidata num Hub limpo, use `make up ECR=1 VERSION=v0.1.0-alpha.3`.
Confira [staging no ECR, instalação e aceite da candidata](iacstack-candidate.md).

Pré-requisitos: Bash, Python 3 com PyYAML, jq, Git, Make, AWS CLI v2, Terraform, kubectl e Docker com buildx. Preparar o profile platform-hub, cadastro das contas, referências Git e o arquivo local hub.auto.tfvars via make configure ou manualmente conforme o guia de pré-requisitos. Usar checkout limpo da main publicada, sem migração de backend pendente. Verificar os custos e as permissões antes de iniciar. A execução requer terminal interativo para SSO e aprovação do Terraform.

```bash
make help
make configure
make preflight
make status
make show-steps
make check-labs
make up-01
make up-05
make up-all-steps
# Aliases: make up ou make all
```

Os alvos up-01 a up-08 instalam apenas a etapa solicitada; o preflight confere a presença real das dependências anteriores e interrompe em caso de falta, sem reinstalá-las. Uma demo removida durante a limpeza pode precisar ser reinstalada para retomar a montagem cumulativa. make up ou make up-all-steps executa as oito em ordem, interrompendo na primeira falha. Não executar simultaneamente em outro terminal. Cada etapa inicia uma sessão Bash própria na raiz do monorepo. O Lab 03 cria um NLB público temporário e imprime a URL HTTPS. Remova-o no teardown, mesmo se a subida parar numa etapa posterior. A instalação cria as Applications de demonstração dos Labs 02, 06 e 08, mas não roda smoke Pods, Workflows avulsos, testes de schema, alterações de CIDR, drift, destroy, prune ou limpeza. Esperas de disponibilidade e verificação de dependências fazem parte da instalação. A aprovação do Terraform do Hub não é automatizada; não há -auto-approve.

As fontes Git das Applications são fixadas no SHA publicado do checkout na instalação; as versões Helm são preservadas. Auto-sync e self-heal são habilitados, prune automático não. Alterações de revisão são explícitas para não misturar código e imagens nem disparar testes enquanto outras etapas estão em andamento. O Makefile não realiza upgrades de runtime com CRs existentes, migração de state ou teardown. Para remover recursos, seguir os guias em ordem inversa.

[← Página inicial](../README.md) · [Arquitetura](../docs/architecture.md) · [Fundamentos](../docs/fundamentos/README.md)

[Demo opcional de EC2, OPA e drift na conta do Hub](iacstack-ec2-demo.md): alternativa à Etapa 06 após o runtime.
