# Teste manual — Rede e EKS da UAT

## Objetivo

Conferir a rede após o [Lab 14](../14-uat-network.md) e os três EKS após o [Lab 15](../15-uat-eks.md). Os comandos apenas consultam a AWS.

## Rede

`uat_connect` confirma a revisão e a conta. O bloco verifica doze sub-redes distintas, com três AZs por grupo.

```bash
source labs/uat.sh
uat_connect 14
uat_ready contoso-bank-uat-network
prefix=/platform/contoso-bank/uat/network
bridge="$(uat ssm get-parameters-by-path --path "$prefix/" --output json |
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
test "$(printf '%s
' "${ids[@]}" | sort -u | wc -l)" -eq 12
```

Para conferir também as três sub-redes de ALB sem criar nada, carregue o helper da [publicação opcional](spoke-apps-alb.md). Ele confirma o cadastro no SSM, as três AZs, a ausência de IP público automático e a rota pelo Internet Gateway.

```bash
source labs/spoke-apps-alb.sh
spoke_alb_subnets
```

## Clusters

Depois do `Ready` de EKS, confirme que só o Management aceita a API pública do lab e que as sub-redes dos três clusters batem com o Bridge.

```bash
uat_connect 15
uat_ready contoso-bank-uat-eks
for pair in management:management pci:web-pci nonpci:web-nonpci; do
  profile="${pair%%:*}"
  group="${pair#*:}"
  subnets="$(uat ssm get-parameter --name "/platform/contoso-bank/uat/network/$group-subnet-ids" --query Parameter.Value --output text)"
  uat eks describe-cluster --name "contoso-bank-uat-$profile" --output json |
    jq -e --arg profile "$profile" --arg subnets "$subnets" '
      .cluster.status == "ACTIVE" and
      (.cluster.resourcesVpcConfig |
        .endpointPrivateAccess and
        (.endpointPublicAccess == ($profile == "management")) and
        ((.subnetIds | sort) == ($subnets | split(",") | sort)))'
done
```
