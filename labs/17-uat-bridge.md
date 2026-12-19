# Etapa 17 — Consumo do Bridge pelo ESO

## Objetivo

Validar o acesso ao Parameter Store sem chaves estáticas.

## O que será feito

Vamos sincronizar o SecretStore e o ExternalSecret que pedem ao ESO os metadados não secretos publicados pelas stacks de IAM, Network e EKS.

- Os primeiros comandos verificam o destino, a stack de EKS e a saúde do ESO. `uat_application` entrega os manifests pelo Argo CD.
- `uat_wait_bridge` usa um kubeconfig temporário e espera o SecretStore e os três ExternalSecrets, sem imprimir os valores.

<!-- make:up -->
```bash
source labs/uat.sh
uat_connect 17
uat_ready contoso-bank-uat-eks
hub -n argocd wait application/uat-eso --for=jsonpath='{.status.health.status}'=Healthy --timeout=5m
uat_application uat-bridge
uat_wait_bridge uat-vpc uat-iam uat-eks
```

## Por que fizemos assim

Os IDs, ARNs e endpoints são metadados não secretos. A role do ESO lê os caminhos autorizados no SSM; ela não lê a senha do Aurora. Os labs 20 e 21 sincronizam seus próprios metadados separadamente.

## Resultado esperado

SecretStore e ExternalSecret ficam `Ready`: o ESO leu os metadados de IAM, Network e EKS do Parameter Store e o materializou no cluster. Esse é o teste de consumo do Bridge; o Argo CD sincronizou os manifests, sem acessar o state Terraform.

## O que observar

Em caso de erro, conferir a ServiceAccount, a associação e os eventos do ESO. Para desmontar, remover primeiro o consumo, os add-ons e o registro por exclusão aprovada. Destruir primeiro as ofertas opcionais, depois EKS, Network e IAM via GitOps. O [teardown](../workflow-plane/argocd/hub/teardown.md) detalha a ordem. Preservar as roles de bootstrap e os states.

Para conferir cada valor, use a [checagem manual do GitOps Bridge](apoio/bridge-values.md). Ela não imprime os valores nem muda o ambiente.
