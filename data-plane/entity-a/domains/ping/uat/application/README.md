# Ping UAT — Non-PCI

Aplicação de exemplo no namespace `ping`: `GET /healthz` responde `pong`. Sem banco, bucket, identidade AWS ou exposição pública. O Argo CD da Spoke sincroniza esses manifests no EKS Non-PCI.

O cluster precisa do NodePool `small-uat` e do namespace `ping`. Para ver os manifests sem acessar o cluster: `kubectl kustomize data-plane/entity-a/domains/ping/uat/application`.
