# Faturas UAT — aplicação

Manifests Kustomize para o EKS **Non-PCI**, no namespace preparado `faturas`. Não há Ingress, LoadBalancer nem acesso público ao serviço.

- `bridge.yaml`: o ESO do Non-PCI lê os seis valores permitidos no Parameter Store e materializa `faturas-runtime`. Ele contém **metadados**, inclusive o ARN da credencial (identificador, não senha); não lê Secrets Manager.
- `deployment.yaml`: usa o ServiceAccount `faturas` com EKS Pod Identity. O próprio app usa o SDK para acessar o bucket e ler a credencial exata no Secrets Manager, e conecta ao PostgreSQL com TLS. O init container prepara o schema de forma idempotente; o servidor continua com uma réplica.
- `service.yaml`: ClusterIP HTTP; use acesso privado autorizado para testar. A liveness `/health` não depende da infraestrutura, e a readiness `/ready` verifica banco e bucket.
- `kustomization.yaml`: fixa a mesma imagem versionada no servidor e no init container. O pacote no GitHub Container Registry é público e não usa Secret de pull.

Não faça backup ou dump do Secret na saída do lab. Para conferir a entrega offline: `kubectl kustomize data-plane/entity-a/domains/faturas/uat/application`.
