# ObjectStorage de Cartões e Faturas

Raiz Terraform para a [Etapa 20](../../../labs/20-uat-object-storage.md), executada pela pipeline do IaCStack no Hub. A role Execution da UAT cria um bucket privado para PDFs; a aplicação futura usa identidade de workload separada, sem chaves persistentes.

- [Módulo reutilizável](../../modules/object-storage/main.tf): bloqueio de acesso público, ACLs desabilitadas, SSE-S3 e política que nega transporte sem TLS. Nenhum `Allow` na política do bucket.
- [GitOps Bridge](../../modules/gitops-bridge/README.md): nome e região em `/platform/<entity>/<environment>/faturas-s3/{bucket-name,region}`. Nada de credenciais ou conteúdo de objetos no SSM.
- Nome: `<entity>-<environment>-<account-id>-cartoes-faturas`. O state é exclusivo da stack `object-storage`; não depende do state da rede ou do EKS.
- A futura role dedicada `<entity>-<environment>-cartoes-faturas` entra no CD, não nesta stack. A Etapa 20 verifica a leitura pelo ESO no Management; a associação Pod Identity ao ServiceAccount do workload fica para o CD. O acesso da aplicação será limitado ao próprio bucket e aos objetos `invoices/*`.
- O Terraform não apaga os PDFs automaticamente (`force_destroy = false`). No teardown, revisar o conteúdo e tratar os objetos autorizados antes de aprovar a remoção de um bucket não vazio.

[Implementação](main.tf) · [Entradas](variables.tf) · [Saídas](outputs.tf) · [Versões](versions.tf) · [Testes](tests/object-storage.tftest.hcl)
