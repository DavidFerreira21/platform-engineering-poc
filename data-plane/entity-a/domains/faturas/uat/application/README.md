# Faturas UAT — pedido da aplicação

O Argo CD local sincroniza `microservice.yaml` no EKS PCI, no namespace `faturas` preparado no onboarding. O Crossplane reconcilia o Deployment, o Service ClusterIP e o ServiceAccount `faturas`. O pedido fixa o digest usado pelo servidor e pelo init container.

O ESO é instalado e sincronizado pelo Argo separadamente. `bridge.yaml` lê somente os metadados do Parameter Store e materializa `faturas-runtime`. O app usa EKS Pod Identity para acessar o bucket privado e ler a credencial exata do Aurora no Secrets Manager. A conexão PostgreSQL usa TLS; não imprima o Secret.

[Subir e validar no Lab 22](../../../../../../labs/22-uat-faturas.md).
