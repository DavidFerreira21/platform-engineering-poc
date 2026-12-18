# Ping UAT — chart da aplicação

O Argo CD local do Management usa [o chart Helm](chart/Chart.yaml) e os valores versionados para renderizar e reconciliar o Deployment e o Service ClusterIP no EKS Non-PCI. O namespace e o NodePool vêm do onboarding. Ping não usa banco, bucket nem identidade AWS; `GET /healthz` retorna `pong`.

[Subir e validar no Lab 22](../../../../../../labs/22-uat-faturas.md).
