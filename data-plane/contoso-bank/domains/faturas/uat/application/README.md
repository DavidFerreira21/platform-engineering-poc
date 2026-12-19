# Faturas UAT — chart da aplicação

O Argo CD local do Management usa [o chart Helm](chart/Chart.yaml) e os valores versionados para renderizar os objetos no EKS PCI, no namespace `faturas` preparado no onboarding. Ele administra o Deployment, o Service ClusterIP e o ServiceAccount `faturas`. O chart fixa a imagem usada pelo servidor e pelo init container por digest.

O ESO é entregue por uma Application separada. O GitOps Bridge lê apenas metadados do Parameter Store e materializa `faturas-runtime` no cluster. O app usa EKS Pod Identity para acessar o bucket privado e ler a credencial exata do Aurora no Secrets Manager. A conexão PostgreSQL usa TLS; não imprima o Secret.

[Subir e validar no Lab 22](../../../../../../labs/22-uat-faturas.md).
