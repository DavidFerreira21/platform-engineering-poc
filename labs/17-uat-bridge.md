# Etapa 17 — Consumo do Bridge pelo ESO

## Objetivo

Validar o acesso ao Parameter Store sem chaves estáticas.

## O que será feito

Vamos sincronizar o SecretStore e o ExternalSecret que pedem ao ESO o ID da VPC publicado pelo Terraform.

- Os primeiros comandos verificam o destino, a stack de EKS e a saúde do ESO. `uat_application` entrega os manifests pelo Argo CD.
- O kubeconfig temporário permite consultar o Management sem gravar um contexto permanente. O último `wait` verifica os dois objetos sem imprimir o conteúdo do Secret.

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

## Resultado esperado

SecretStore e ExternalSecret ficam `Ready`: o ESO leu o ID da VPC do Parameter Store e o materializou no cluster. Esse é o teste de consumo do Bridge; o Argo CD sincronizou os manifests, sem acessar o state Terraform.

## O que observar

Em caso de erro, conferir a ServiceAccount, a associação e os eventos do ESO. Para desmontar, remover primeiro o consumo, os add-ons e o registro por exclusão aprovada. Destruir depois a raiz EKS e por último a Foundation via GitOps. Preservar as roles de bootstrap e os states.
