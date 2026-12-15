# Teste manual — Rede e Management da UAT

## Objetivo

Conferir o resultado da [Foundation](../13-uat-spoke-foundation.md) antes de criar os EKS privados.

## O que será feito

Depois da Foundation, `uat_connect` confirma o destino e `uat_ready` confirma a stack. O bloco lê o SSM, verifica se as 12 subnets são distintas e distribuídas em três AZs por grupo e compara as subnets do Management com as do Bridge. São consultas, sem criar nada.

```bash
source labs/uat.sh
uat_connect 13
uat_ready entity-a-uat-spoke-foundation
bridge="$(uat ssm get-parameters-by-path --path /platform/entity-a/uat/spoke-foundation/ --recursive --output json |
  jq -e '.Parameters | map({key: (.Name | split("/") | last), value: .Value}) | from_entries')"
vpc="$(jq -er '."vpc-id"' <<<"$bridge")"
ids=()
for group in management web-pci web-nonpci database; do
  subnets="$(jq -er --arg key "$group-subnet-ids" '.[$key] | split(",") | select(length == 3) | .[]' <<<"$bridge")"
  mapfile -t group_ids <<<"$subnets"
  ids+=("${group_ids[@]}")
  uat ec2 describe-subnets --subnet-ids "${group_ids[@]}" --output json |
    jq -e --arg vpc "$vpc" 'all(.Subnets[]; .VpcId == $vpc and .MapPublicIpOnLaunch == false)
      and ([.Subnets[].AvailabilityZone] | unique | length == 3)'
done
test "$(printf '%s\n' "${ids[@]}" | sort -u | wc -l)" -eq 12
uat eks describe-cluster --name entity-a-uat-management --output json |
  jq -e --arg arn "$management_arn" --argjson bridge "$bridge" '
    .cluster.arn == $arn and .cluster.status == "ACTIVE" and
    (.cluster.resourcesVpcConfig.subnetIds | sort) == ($bridge["management-subnet-ids"] | split(",") | sort)'
```

## Por que fizemos assim

A raiz seguinte lê o SSM da UAT. As subnets de database ficam reservadas, sem criar banco.

## Resultado esperado

Os quatro grupos têm três subnets na VPC correta e o EKS Management usa o grupo esperado. Isso confirma que a base está pronta para o Lab 15.

## O que observar

Se uma consulta falhar, conferir a conta, os parâmetros e o plano anterior. Só avançar para a [Etapa 15](../15-uat-eks.md) com os quatro grupos válidos.
