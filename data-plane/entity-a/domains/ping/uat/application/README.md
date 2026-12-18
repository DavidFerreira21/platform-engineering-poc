# Ping UAT — pedido da aplicação

O Argo CD local sincroniza `microservice.yaml` no EKS Non-PCI. O Crossplane reconcilia Deployment e Service ClusterIP. O namespace e o NodePool vêm do onboarding. O Ping não usa banco, bucket nem identidade AWS; `GET /healthz` retorna `pong`.

[Subir e validar no Lab 22](../../../../../../labs/22-uat-faturas.md).
