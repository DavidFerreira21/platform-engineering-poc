# ADR-0004 — AWS real, segurança e entrega incremental

**Estado:** decisão vigente, implementação em andamento · **Data:** 19/11/2026

**Decisão.** Na Etapa 01, o Platform Team prepara o bucket S3 de state antes de provisionar o Hub EKS Auto Mode. O bootstrap manual usa esse backend com locking por arquivo desde o primeiro apply. O bucket é dedicado ao Hub e pode ser removido após destruir a stack. O TerraformStack usa outro bucket central na conta da plataforma, com chaves segregadas por entidade, ambiente e stack; artifacts privados ficam em prefixo próprio. A Pod Identity acessa o S3; o provider assume a role de destino. O cadastro comum define as contas e o padrão de roles. A Etapa 02 valida o primeiro sync GitOps. O Hub recebe o TerraformStack e depois o Crossplane para os aceites com recursos Kubernetes. As Etapas 09–10 consolidam os pré-requisitos das spokes. [Roteiro](../learning-roadmap.md)

**Identidade.** A Etapa 11 valida o registro UAT e o acesso humano via IAM Identity Center. A Etapa 12 comprova a sessão temporária de origem do Pod no Hub EKS, a assunção da role autorizada de UAT e o backend S3 segregado. A Etapa 13 aplica a Network da spoke com aprovação vinculada ao plano. Management, Non-PCI, GitOps e Bridge seguem nas Etapas 14–18. [Registro UAT](../learning-roadmap.md#etapa-11--registro-de-uat) · [Identidade do executor](../learning-roadmap.md#etapa-12--identidade-do-executor-e-state)

**Governança:** cada operação AWS exige STS para confirmar identidade/conta, região, IAM mínimo, credenciais temporárias, custo, aprovação explícita e plano de cleanup. `apply` e `destroy` nunca estão autorizados por documentação. Terraform state separado por escopo e fora do Git; sem segredos/certificados/kubeconfig reais em commits. Remoção de registro YAML não deleta conta AWS. EKS destrutivo exige gate. Capabilities precisam de política de retenção/deletion testada; finalizers não são aprovação humana.

**Riscos:** validar operators/agentes, custos e requisitos PCI antes de Auto Mode. Um Argo CD não deve administrar PCI/Non-PCI sem revisão dos limites administrativos. Comprovar tentativas indevidas negadas entre Domain e conta/Environment. Observar drift, logs, eventos e trilha de auditoria.

[Arquitetura](../architecture.md) · [Roadmap](../learning-roadmap.md)

**Conectividade GitOps:** VPCs Platform, UAT e PROD isoladas, com NAT e endpoints EKS privados. O Hub admite acesso público restrito ao CIDR do operador durante o bootstrap; Argo CD central gerenciado pela AWS acessa os destinos por ARN e Access Entries. Ver [ADR-0008](0008-managed-argocd-connectivity.md).
