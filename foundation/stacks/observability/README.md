# Observabilidade da Spoke UAT

A intenção `contoso-bank-uat/contoso-bank-uat-observability` é sincronizada pelo Argo CD do Hub e executada no IaC Stack central. O perfil `observability` resolve a conta UAT; OPA exige aprovação humana e não autoriza essa raiz em PRD. O state usa `backend/contoso-bank/uat/observability/terraform.tfstate` no bucket central, no escopo já autorizado de TerraformClient.

- Seis regras TCP 30417 no security group primário do EKS Management liberam a ingestão OTLP do lab somente para as sub-redes PCI e Non-PCI da UAT verificadas no Bridge. Nenhum load balancer é criado.
- Um [workspace AMP](https://docs.aws.amazon.com/prometheus/latest/userguide/AMP-workspace.html) recebe métricas via [remote write](https://docs.aws.amazon.com/prometheus/latest/userguide/AMP-APIReference-RemoteWrite.html).
- Loki e Tempo usam buckets privados distintos, com bloqueio público, HTTPS obrigatório e SSE-S3. A raiz não gera chaves AWS nem instala workloads ou identidades de runtime.
- O [GitOps Bridge](../../modules/gitops-bridge/README.md) publica cinco parâmetros String Standard não secretos em `/platform/contoso-bank/uat/observability/`: `amp-workspace-id`, `amp-remote-write-url`, `loki-bucket-name`, `tempo-bucket-name` e `region`.

Na desmontagem, pare os produtores e remova apenas os objetos dos dois buckets de observabilidade recém-criados antes de aprovar o destroy. O Terraform não apaga objetos implicitamente (`force_destroy = false`). Não esvazie os buckets centrais de state nem o bucket de Faturas.

[Implementação](main.tf) · [Entradas](variables.tf) · [Saídas](outputs.tf) · [Consultas](data.tf) · [Versões](versions.tf) · [Testes](tests/observability.tftest.hcl)
