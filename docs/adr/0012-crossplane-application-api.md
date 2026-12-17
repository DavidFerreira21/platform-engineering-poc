# ADR-0012 — Terraform na AWS, Crossplane na API de aplicações

**Status:** aceito para a arquitetura-alvo; implementação e validação pendentes. O Lab 22 e o Make mantêm o caminho de referência atual.

## Contexto

A POC quer permitir que a squad declare um microsserviço na API do Kubernetes sem escrever todos os manifests da aplicação. Isso não exige trocar o motor que provisiona infraestrutura AWS, nem atribuir o mesmo recurso a dois reconciliadores.

## Decisão

| Responsabilidade | Componente |
| :--- | :--- |
| Provisionar e manter recursos AWS: IAM, VPC, EKS, S3, Aurora e demais recursos externos da trilha | Terraform; bootstrap inicial externo e depois execução governada via IaC Stack/Argo Workflows |
| Versionar e sincronizar a intenção no destino autorizado | Git e Argo CD; central para infraestrutura, local para aplicações |
| Expor o contrato de microsserviço e reconciliar os recursos Kubernetes compostos | Crossplane; por exemplo, Deployments, Services, ServiceAccounts e políticas de aplicação, conforme a oferta |
| Preparar namespaces e controles de aplicação que pertençam à oferta | Crossplane, em um contrato de onboarding com o escopo e as permissões adequadas |
| Testar código, construir e publicar a imagem | CI no repositório da aplicação |
| Disponibilizar metadados não secretos da AWS à aplicação | GitOps Bridge existente: Terraform publica em SSM e ESO disponibiliza no Kubernetes |

O Crossplane não cria nem gerencia o EKS na AWS, o banco ou o bucket. O pedido de microsserviço consome as referências aprovadas; se faltar infraestrutura, a evolução entra no fluxo Terraform. O Argo CD sincroniza o pedido e as definições GitOps; objetos gerados pela composição não devem ser aplicados diretamente pelo Argo CD.

## Escopo e validação

Um `Microservice` namespaced pode compor recursos dentro do próprio namespace. Como `Namespace` é um objeto de escopo de cluster, sua criação exige uma fronteira separada, com acesso restrito; a API acessível às squads não ganha permissões de cluster só por precisar de um namespace. A colocação do Crossplane e o mecanismo de entrega a clusters autorizados permanecem decisões de implementação. Não alterar o isolamento PCI/Non-PCI.

Antes de migrar o deploy de referência, validar em UAT: revisão do pedido em Git, sincronização pelo Argo CD, criação dos recursos pelo Crossplane, acesso às dependências sem ler o state Terraform, status observável e correção de drift. Antes de migrar, documentar a adoção de objetos e validar exclusão e retenção. Namespace compartilhado pertence ao onboarding: excluir um microsserviço não pode remover esse namespace, seus outros workloads ou recursos AWS. Não adotar objetos ainda gerenciados pelo Argo CD sem uma migração explícita de ownership.

Esta decisão complementa o [ADR-0011](0011-iacstack-central-first.md). Nenhum cluster ou recurso é alterado por este ADR.

Referências: [Crossplane: introdução às composições de aplicações](https://docs.crossplane.io/latest/get-started/get-started-with-composition/) · [Escopo de XRDs](https://docs.crossplane.io/latest/composition/composite-resource-definitions/).
