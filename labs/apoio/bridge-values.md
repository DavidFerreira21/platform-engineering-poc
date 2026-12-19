# Conferir os valores do GitOps Bridge na UAT

## Objetivo

Verificar se o ESO materializou no Management os mesmos metadados registrados no Parameter Store, sem mostrar os valores no terminal. O estado `Ready` confirma que o ESO reportou sucesso; esta checagem opcional detecta chaves faltando e divergências em relação ao SSM naquele momento.

## IAM, Network e EKS

Depois da [Etapa 17](../17-uat-bridge.md), rode os comandos na raiz do repositório com o perfil do operador UAT. Eles não criam ou corrigem recursos.

```bash
source labs/uat.sh
source labs/spoke-apps-alb.sh
source labs/bridge-values.sh
uat_connect 17 &&
  uat_ready contoso-bank-uat-iam &&
  uat_ready contoso-bank-uat-network &&
  uat_ready contoso-bank-uat-eks &&
  uat_bridge_check_core_values
```

O resultado esperado é: dois metadados de IAM, cinco de Network e seis de EKS iguais nos respectivos Secrets. As três sub-redes públicas de ALB são conferidas separadamente no SSM e na VPC, porque o consumidor é a [publicação opcional](spoke-apps-alb.md), não o ESO. Não é preciso criar um ALB para verificar as sub-redes.

## S3 e Aurora

Se também executou as [ofertas S3](../20-uat-object-storage.md) e [Aurora](../21-uat-database.md), confira os Secrets de metadados no Management:

```bash
source labs/uat.sh
source labs/bridge-values.sh
uat_connect 21 &&
  uat_ready contoso-bank-uat-object-storage &&
  uat_ready contoso-bank-uat-database &&
  uat_bridge_check_metadata faturas-s3 &&
  uat_bridge_check_metadata faturas-database
```

O ARN do Secrets Manager é só um identificador. O script não consulta o conteúdo desse secret nem verifica a autenticação da aplicação no banco. Para isso, use o [teste da aplicação no PCI](../22-uat-faturas.md).

## Se aparecer divergência

Confira se a associação Pod Identity e os ExternalSecrets estão saudáveis. Se a atualização do SSM acabou de ocorrer, espere o ESO completar o ciclo de atualização e repita a checagem. Não imprima Secrets ou use o state Terraform para tentar corrigir a verificação.
