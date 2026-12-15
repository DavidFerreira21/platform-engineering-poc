# Guias das etapas

O lab usa o **Hub EKS Auto Mode**. As etapas seguem a ordem de dependências do roteiro. A coluna de disponibilidade indica se o guia já traz comandos ou descreve a entrega prevista. [Estado da POC e evidências](../docs/learning-roadmap.md#estado-da-poc)

| Passo | Guia de montagem |
| :--- | :--- |
| **01** | [Preparar contas, entidades e ambiente](00-prerequisites.md) |
| **02** | [Bootstrap do Hub EKS Auto Mode](01-platform-management-cluster.md) |
| **03** | [Instalar Argo Workflows](03-argo-workflows.md) |
| **04** | [API](04-iacstack-crd.md) e [runtime do IaC Stack](05-iacstack-runtime.md) |
| **05** | [Instalar Crossplane Core](07-crossplane-core.md) |
| **06** | [Subir a Spoke Foundation via GitOps](09-14-uat-spoke-foundation.md) e [validar a rede](14-uat-network.md) |
| **07** | [EKS privados](15-uat-eks.md), [Argo CD local e ESO](16-uat-management.md) e [teste do Bridge](17-uat-bridge.md) |

Validação funcional, incluindo primeiro sync, Simulator e LabMessage: [testes manuais no EKS](testes-eks.md). Os alvos antigos do Makefile ficam disponíveis para reprodução pontual.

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

O lab usa a release oficial do IaCStack e o [runner da POC publicado no GHCR](../workflow-plane/argocd/hub/catalog/iacstack/iacstack-pipeline.yaml).

Pré-requisitos: Bash, Python 3 com PyYAML, jq, Git, Make, AWS CLI v2, Terraform e kubectl. Preparar o profile platform-hub, cadastro das contas, referências Git e o arquivo local hub.auto.tfvars via make configure ou manualmente conforme o guia de pré-requisitos. Usar checkout limpo da main publicada, sem migração de backend pendente. Verificar os custos e as permissões antes de iniciar. A execução requer terminal interativo para SSO e aprovação do Terraform.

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
# make up instala somente o Hub
make uat  # Hub existente, na revisão publicada
make all  # reconstrução completa, Hub e UAT
```

O `make up` (ou `make up-all-steps`) executa os alvos históricos **01, 03, 04, 05 e 07**. `make up-02`, `make up-06` e `make up-08` são exercícios opcionais para repetir verificações, não dependências. O preflight de cada alvo verifica os componentes da trilha base, sem reinstalá-los. A Etapa 03 mantém a UI local. [`make argo-ui`](03-argo-ui.md) publica um ALB HTTPS opcional com custo. O Terraform do Hub continua exigindo aprovação interativa.

As fontes Git das Applications são fixadas no SHA publicado do checkout na instalação; as versões Helm são preservadas. Auto-sync e self-heal são habilitados, prune automático não. Alterações de revisão são explícitas para não misturar código e imagens nem disparar testes enquanto outras etapas estão em andamento. O Makefile não realiza upgrades de runtime com CRs existentes, migração de state ou teardown. Para remover recursos, seguir os guias em ordem inversa.

[← Página inicial](../README.md) · [Arquitetura](../docs/architecture.md) · [Fundamentos](../docs/fundamentos/README.md)

[Demo opcional de EC2, OPA e drift na conta do Hub](iacstack-ec2-demo.md): alternativa à Etapa 06 após o runtime.
