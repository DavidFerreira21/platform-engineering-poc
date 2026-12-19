# Foundation — observabilidade central do Hub

Root opt-in dos [Labs 26d](../../../labs/26d-hub-grafana.md) e [26e](../../../labs/26e-hub-private-observability.md). Não faz parte de `make all`. A conta da Plataforma é dona do Grafana, do endpoint consumidor e da zona privada de consulta; UAT é dona da role leitora do AMP, do Resource Gateway e da Resource Configuration. Não altera a base de ingestão do Lab 26a.

Neste recorte, a revisão e aplicação deste root cross-account são explícitas via Terraform com os profiles SSO dos dois lados e state dedicado no bucket do Hub. É uma exceção operacional do lab, não uma ampliação das roles de execução UAT do IaCStack. O state não recebe senhas, certificados ou tokens Grafana. O Gateway e o ALB são reconciliados pelo EKS Auto Mode, não por esta raiz.

`private_read = null` entrega Grafana e IAM para AMP. Configure `private_read` após obter o hostname real do ALB interno criado pelo Gateway. O DNS regional da associação Resource entra em `endpoint_dns`, depois que o endpoint existir. A zona privada é criada exclusivamente para o lab; em instalações compartilhadas, adapte o registro à zona existente sem sobrescrevê-la.
