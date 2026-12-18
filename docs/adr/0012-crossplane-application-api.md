# ADR-0012 — Terraform na AWS, Crossplane na API de aplicações

**Status: adiado.** O protótipo anterior não integra a trilha atual. [ADR-0013: decisão vigente para o Lab 22](0013-helm-application-delivery.md).

## Contexto

A POC quer permitir que a squad declare um microsserviço na API do Kubernetes sem escrever todos os manifests da aplicação. Isso não exige trocar o motor que provisiona infraestrutura AWS, nem atribuir o mesmo recurso a dois reconciliadores.

## Proposta anterior (não ativa)

| Responsabilidade | Componente |
| :--- | :--- |
| Provisionar e manter recursos AWS: IAM, VPC, EKS, S3, Aurora e demais recursos externos da trilha | Terraform; bootstrap inicial externo e depois execução governada via IaC Stack/Argo Workflows |
| Versionar e sincronizar a intenção no destino autorizado | Git e Argo CD; central para infraestrutura, local para aplicações |
| Expor o contrato de microsserviço e reconciliar os recursos Kubernetes compostos | Crossplane; por exemplo, Deployments, Services, ServiceAccounts e políticas de aplicação, conforme a oferta |
| Preparar namespaces e controles de aplicação que pertençam à oferta | Crossplane, em um contrato de onboarding com o escopo e as permissões adequadas |
| Testar código, construir e publicar a imagem | CI no repositório da aplicação |
| Disponibilizar metadados não secretos da AWS à aplicação | GitOps Bridge existente: Terraform publica em SSM e ESO disponibiliza no Kubernetes |

O Crossplane não cria nem gerencia o EKS na AWS, o banco ou o bucket. O bootstrap existente de IAM e Pod Identity da aplicação permanece separado, via helper de CloudFormation do Lab 22. Esta exceção já existente não transfere roles ou associações AWS ao Crossplane. O pedido de microsserviço consome as referências aprovadas; se faltar infraestrutura, a evolução entra no fluxo Terraform. O Argo CD sincroniza o pedido e as definições GitOps; objetos gerados pela composição não devem ser aplicados diretamente pelo Argo CD.

## Escopo e validação

Um `Microservice` namespaced pode compor recursos dentro do próprio namespace. Como `Namespace` é um objeto de escopo de cluster, sua criação exige uma fronteira separada, com acesso restrito; a API acessível às squads não ganha permissões de cluster só por precisar de um namespace. No protótipo anterior do Lab 22, Crossplane rodava nos clusters de workloads PCI e Non-PCI, com a API instalada em cada destino. Argo CD local no Management sincronizava as solicitações nos destinos autorizados. O chart oficial instalava somente o runtime Crossplane; a aplicação usava XRD e Composition. Não alterar o isolamento PCI/Non-PCI.

Critérios do protótipo anterior, não do Lab 22 vigente: revisão do pedido em Git, sincronização pelo Argo CD, criação dos recursos pelo Crossplane, acesso às dependências sem ler o state Terraform, status observável e correção de drift. Se houver um ambiente do lab antigo, não adotar objetos por acidente: planejar a migração ou reconstruir a partir de um ambiente limpo e validar exclusão e retenção. Namespace compartilhado pertence ao onboarding: excluir um microsserviço não pode remover esse namespace, seus outros workloads ou recursos AWS. Não adotar objetos ainda gerenciados pelo Argo CD sem uma migração explícita de ownership.

Esta decisão complementa o [ADR-0011](0011-iacstack-central-first.md). Nenhum cluster ou recurso é alterado por este ADR.

Referências: [Crossplane: introdução às composições de aplicações](https://docs.crossplane.io/latest/get-started/get-started-with-composition/) · [Escopo de XRDs](https://docs.crossplane.io/latest/composition/composite-resource-definitions/).

## Se retomarmos a proposta

Avaliar primeiro uma API no Hub com a intenção versionada no Git, sem dar ao Hub acesso direto às APIs PCI e Non-PCI. O Argo CD da Spoke deve continuar sendo o único a aplicar os workloads. A integração com o Argo, o status e a exclusão precisam de uma decisão própria; as evidências do protótipo local não validam esse desenho.
