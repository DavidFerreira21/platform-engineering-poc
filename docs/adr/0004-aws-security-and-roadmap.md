# ADR-0004 — AWS real, segurança e entrega incremental

**Estado:** decisão vigente, implementação em andamento · **Data:** 19/11/2026

**Decisão.** Na Etapa 00, o Platform Team prepara os dois buckets S3 via AWS CLI antes de provisionar o Hub EKS Auto Mode. O bootstrap manual usa esse backend com locking por arquivo desde o primeiro apply. O bucket é dedicado ao Hub e pode ser removido após destruir a stack. O IaCStack usa outro bucket central na conta da plataforma, com chaves segregadas por entidade, ambiente e stack; artifacts privados ficam em prefixo próprio. A Pod Identity entrega a Client da Plataforma para o S3. A pipeline prepara as credenciais da Execution para o provider AWS, passando pela Client do destino em operações cross-account. O cadastro comum define as contas e o padrão de roles. A Etapa 02 valida o primeiro sync GitOps. O Hub recebe o IaCStack e depois o Crossplane para os aceites com recursos Kubernetes. As Etapas 09–10 consolidam os pré-requisitos das spokes. [Roteiro](../learning-roadmap.md)

**Identidade.** A UAT reutiliza a Client e a Execution já provisionadas. A Etapa 05 instala o RBAC de claim. O primeiro Workflow confere a identidade da Execution e o backend antes do plan da Spoke Foundation. A Etapa 13 provisiona rede e Management com aprovação vinculada ao plano. Non-PCI, GitOps e consumo do Bridge seguem nas Etapas 15–18. [Pré-requisitos UAT](../../labs/09-14-uat-spoke-foundation.md#pré-requisitos-para-a-spoke-foundation)

**Governança:** cada operação AWS exige STS para confirmar identidade/conta, região, IAM mínimo, credenciais temporárias, custo, aprovação explícita e plano de cleanup. `apply` e `destroy` nunca estão autorizados por documentação. Terraform state separado por escopo e fora do Git; sem segredos/certificados/kubeconfig reais em commits. Remoção de registro YAML não deleta conta AWS. EKS destrutivo exige gate. Capabilities precisam de política de retenção/deletion testada; finalizers não são aprovação humana.

**Riscos:** validar operators/agentes, custos e requisitos PCI antes de Auto Mode. Um Argo CD não deve administrar PCI/Non-PCI sem revisão dos limites administrativos. Comprovar tentativas indevidas negadas entre Domain e conta/Environment. Observar drift, logs, eventos e trilha de auditoria.

[Arquitetura](../architecture.md) · [Roadmap](../learning-roadmap.md)

**Conectividade GitOps:** VPCs Platform, UAT e PROD isoladas, com NAT e endpoints EKS privados. O Hub admite acesso público restrito ao CIDR do operador durante o bootstrap; Argo CD central gerenciado pela AWS acessa os destinos por ARN e Access Entries. Ver [ADR-0008](0008-managed-argocd-connectivity.md).
