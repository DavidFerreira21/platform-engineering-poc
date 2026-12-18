# ADR-0013 — Helm e Argo CD para a entrega de aplicações

**Status: aceito para a trilha do Lab 22.** A validação da entrega ponta a ponta na AWS é separada.

## Decisão

- **Infraestrutura AWS:** IaC Stack orquestra Terraform para provisionar e manter EKS, S3, Aurora e demais recursos da trilha. O helper de CloudFormation da Pod Identity de Faturas continua uma exceção de bootstrap; não pertence ao chart.
- **Entrega de aplicações:** charts Helm e valores no Git definem o desejado. O Argo CD do Management renderiza os charts e é o único a aplicar e reconciliar os workloads: Faturas no PCI e Ping no Non-PCI. Não há `helm install` independente desses mesmos workloads.
- **Fronteira:** o Hub não ganha acesso direto às APIs dos clusters de workload. Namespaces e controles compartilhados permanecem no onboarding da Spoke. O GitOps Bridge e o ESO continuam entregando metadados do ambiente, não credenciais AWS dentro do chart.
- **Evolução:** o [ADR-0012](0012-crossplane-application-api.md) registra a ideia de uma API com Crossplane, adiada. Nenhuma instalação Crossplane participa do Lab 22 ativo.

## Motivação e consequências

O lab pode provar o caminho Git → Argo CD → workload sem introduzir uma segunda API para aplicações, um publicador de commits ou reconciliação concorrente. A squad mantém código e CI em repositório separado; o monorepo mantém a referência de CD. Uma versão anterior com outro responsável pelos objetos não deve ser adotada silenciosamente: siga a migração ou desmontagem documentada na revisão usada para instalá-la.

[Lab 22](../../labs/22-uat-faturas.md) · [IaC Stack e Terraform](0011-iacstack-central-first.md) · [Helm no Argo CD](https://argo-cd.readthedocs.io/en/stable/user-guide/helm/)
