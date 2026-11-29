# Guias das etapas

O lab usa o **Hub EKS Auto Mode**. As etapas seguem a ordem de dependências do roteiro. A coluna de disponibilidade indica se o guia já traz comandos ou descreve a entrega prevista. [Estado da POC e evidências](../docs/learning-roadmap.md#estado-da-poc)

| Etapa | Guia | Disponibilidade |
| :--- | :--- | :--- |
| **00** | [Documentação e monorepo](../docs/repository-structure.md) | Referência da estrutura |
| **01** | [Bootstrap do Hub EKS Auto Mode](01-platform-management-cluster.md) | Workload de teste validado; novo bootstrap Argo CD pendente de aceite |
| **02** | [Primeiro sync no Argo CD gerenciado](02-argocd-central.md) | Primeiro sync comprovado na revisão anterior; novo modelo pendente de aceite |
| **03** | [Argo Workflows](03-argo-workflows.md) | Smoke test com Helm CLI validado; instalação via Argo CD pendente de aceite |
| **04** | [API do TerraformStack via GitOps](04-terraformstack-crd.md) | CRD validado anteriormente; novo sync GitOps e testes de schema pendentes de aceite |
| **05** | [Controller e pipeline do TerraformStack](05-terraformstack-runtime.md) | Runtime anterior validado; novo sync GitOps pendente de aceite |
| **06** | [Terraform Stack Simulator de ponta a ponta](06-terraformstack-simulator.md) | Primeiro apply anterior validado; novo fluxo GitOps pendente de aceite |
| **07** | [Crossplane Core e smoke test](07-crossplane-core.md) | Core e API anteriores validados; novo sync GitOps pendente de aceite |
| **08** | [Crossplane de ponta a ponta](08-crossplane-gitops.md) | XR e drift anteriores validados; novo aceite e prune pendentes |

A instalação completa do Crossplane pelo catálogo e os cenários restantes do Simulator seguem com aceites próprios. As etapas seguintes estão no [roteiro](../docs/learning-roadmap.md).

> **Nota histórica.** Os primeiros testes do Control Plane e do Workflow Plane foram feitos em `kind`. Quem quiser repetir o ensaio em um cluster local pode adaptar os manifests por conta própria.

## Como ler e reproduzir uma etapa

Cada guia parte do estado alcançado pela etapa anterior. **Objetivo** e **O que será feito** delimitam a entrega. **Por que fizemos assim** explica as decisões. **O que observar** liga a configuração instalada ao resultado.

Os guias apresentam os comandos em sequência, com descoberta automática de valores e manifests versionados. O provisionamento não depende de Makefile.

Para retomar as Etapas 02–08 em outro terminal, executar `source labs/hub.sh` e `hub_connect` na raiz do repositório. A função resolve a conta e o ARN do Hub usando o perfil autenticado. [Funções do Hub](hub.sh)

- **Observar.** Use consultas, eventos e logs para conferir as dependências e os sinais do sistema.
- **Sincronizar.** Confira a revisão, o destino e o diff de cada Application antes do sync manual. Reutilize os manifests canônicos dos blocos.
- **Executar.** Aplique a validação sobre os componentes instalados. Limpe os recursos do teste quando aplicável e preserve a base compartilhada.

[← Página inicial](../README.md) · [Arquitetura](../docs/architecture.md) · [Fundamentos](../docs/fundamentos/README.md)
