# Etapa 17 — Consumo do Bridge pelo ESO

## Objetivo

Validar o acesso ao Parameter Store sem chaves estáticas.

## O que será feito

Sincronizar SecretStore e ExternalSecret. Conferir a condição Ready no Management com o profile autorizado, sem gravar kubeconfig permanente nem exibir o Secret.

<!-- make:up -->
```bash
source labs/uat.sh
uat_connect 17
uat_ready entity-a-uat-eks
hub -n argocd wait application/uat-eso --for=jsonpath='{.status.health.status}'=Healthy --timeout=5m
uat_application uat-bridge
config="$(mktemp -d)/config"
trap 'rm -f "$config" "$config.tmp" && rmdir "$(dirname "$config")"' EXIT
uat eks update-kubeconfig --name entity-a-uat-management --dry-run --kubeconfig "$config" > "$config.tmp"
mv "$config.tmp" "$config"
kubectl --kubeconfig "$config" --context "$management_arn" -n external-secrets wait \
  secretstore/uat-ssm externalsecret/uat-vpc --for=condition=Ready --timeout=5m
```

## Por que fizemos assim

O ID da VPC é um metadado não secreto. A role de Pod Identity lê somente esse parâmetro. O exercício valida a integração antes de introduzir outros dados.

## O que observar

Em caso de erro, conferir a ServiceAccount, a associação e os eventos do ESO. Para desmontar, remover primeiro o consumo, os add-ons e o registro por exclusão aprovada. Destruir depois a raiz EKS e por último a Foundation via GitOps. Preservar as roles de bootstrap e os states.
