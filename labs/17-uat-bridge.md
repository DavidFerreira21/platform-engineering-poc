# Etapa 17 — Consumo do Bridge pelo ESO

## Objetivo

Sincronizar os 11 parâmetros da UAT no Management usando a Pod Identity do ESO.

## O que será feito

O Argo CD central instala o SecretStore e dois ExternalSecrets. O perfil do operador confere os valores sem exibi-los. Usar `make up-17` após a [Etapa 16](16-uat-management.md). A revisão dos add-ons pode avançar independentemente da infraestrutura já aprovada. O lab exige que a Application de EKS, a pipeline e o IaCStack estejam na mesma revisão de infraestrutura.

Em contas com a policy antiga de um parâmetro, atualizar a policy inline da role do ESO conforme o [bootstrap IAM](../foundation/iam/executor/README.md) antes de sincronizar. O Make não altera o IAM de bootstrap.

<!-- make:up -->
```bash
source labs/uat.sh
uat_connect 17
uat_ready entity-a-uat-eks
hub -n argocd wait application/uat-eso --for=jsonpath='{.status.health.status}'=Healthy --timeout=5m
uat_application uat-bridge
dir="$(mktemp -d)"
trap 'rm -f "$dir/config" && rmdir "$dir"' EXIT
uat eks update-kubeconfig --name entity-a-uat-management --kubeconfig "$dir/config" >/dev/null
mgmt=(kubectl --kubeconfig "$dir/config" --context "$management_arn" -n external-secrets)
"${mgmt[@]}" wait secretstore/uat-ssm externalsecret/uat-vpc externalsecret/uat-eks \
  --for=condition=Ready --timeout=5m

for name in uat-vpc uat-eks; do
  keys="$("${mgmt[@]}" get externalsecret "$name" -o json | jq -er '.spec.data[].remoteRef.key')"
  mapfile -t paths <<<"$keys"
  {
    uat ssm get-parameters --names "${paths[@]}" --output json
    "${mgmt[@]}" get secret "$name" -o json
  } | jq -es --arg name "$name" '
    .[0] as $ssm | .[1].data as $secret |
    ($ssm.Parameters | map({key: (.Name | split("/")[5:] | join("-")), value: (.Value | @base64)}) | from_entries) as $expected |
    ($ssm.InvalidParameters == [] and $secret == $expected and
      ($secret | length) == (if $name == "uat-vpc" then 7 else 4 end))'
  echo "$name confere com o SSM."
done
```

## Por que fizemos assim

O [uat-vpc](../workflow-plane/argocd/management/uat/bridge/vpc.yaml) recebe o ID da VPC, quatro listas de subnets e o nome e endpoint do Management. O [uat-eks](../workflow-plane/argocd/management/uat/bridge/eks.yaml) recebe nome e endpoint de PCI e Non-PCI. Cada grupo tem seu próprio ciclo de atualização de uma hora. A policy permite apenas GetParameter nos 11 caminhos. O operador usa GetParameters para conferir os valores.

Os Secrets ficam em `external-secrets` no Management. Nenhum Secret é replicado automaticamente para PCI ou Non-PCI.

## O que observar

Em caso de erro, conferir a ServiceAccount, a associação e os eventos do ESO. Para desmontar, remover primeiro o consumo, os add-ons e o registro por exclusão aprovada. Destruir depois a raiz EKS e por último a Foundation via GitOps. Preservar as roles de bootstrap e os states.
