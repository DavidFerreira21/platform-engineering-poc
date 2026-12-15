# Etapa 22 — Faturas no EKS Non-PCI

[← Aurora](21-uat-database.md) · [Roteiro](../docs/learning-roadmap.md)

## Objetivo

Implantar Cartões e Faturas no domínio **Faturas**, na UAT Non-PCI. A configuração chega pelo GitOps Bridge e o pod usa EKS Pod Identity; não há senha nem chave AWS no Git ou no Parameter Store.

## O que será feito

- O S3 publica nome e região em `faturas-s3/`. O Aurora publica host, porta, banco e o **ARN identificador** da credencial em `faturas-database/`. Cada oferta mantém seu state.
- O operador usa o perfil UAT já autorizado para preparar as duas associações de Pod Identity e o bootstrap do namespace privado. O relay temporário fica no Management, não recebe credenciais AWS e não torna a API Non-PCI pública.
- Neste lab, usamos a conectividade gerenciada do **Argo CD do Hub** para sincronizar no Non-PCI, sem mudar o bootstrap do Hub. O projeto aceita apenas o repo da POC e o chart do ESO, com destino `faturas`. O Argo CD local instalado no Management continua separado.
- O ESO do **Non-PCI** lê os metadados do SSM e gera `faturas-runtime`. O Kustomize passa esses valores para o init container e o app. O app lê sua credencial diretamente do Secrets Manager e conecta ao Aurora com TLS `verify-full`. O bucket permanece privado; a identidade dos nodes não recebe acesso de aplicação.
- A imagem pública versionada no GHCR é conferida antes de provisionar com `make all`. O serviço é ClusterIP, sem LoadBalancer ou Ingress público.

### Subir

Conclua as etapas 13 a 21 que constam no Make. Revise custos, conta, região e cada pedido de aprovação. O template de Pod Identity é uma operação de bootstrap de IAM da UAT com a sessão do operador, não uma concessão de gestão de policies à role do IaC Stack.

- Os helpers conferem a rede e as duas ofertas e preparam as identidades e o namespace. A conexão temporária é limpa ao sair.
- O primeiro sync instala o ESO no namespace Faturas. O segundo sincroniza os manifests e espera o SecretStore, o ExternalSecret e o rollout, sem imprimir os valores.

<!-- make:up -->
```bash
source labs/uat.sh
source labs/faturas-identity.sh
source labs/faturas-private.sh
bash labs/check-faturas-image.sh
uat_connect 22
uat_ready entity-a-uat-eks
uat_ready entity-a-uat-object-storage
uat_ready entity-a-uat-database
faturas_deploy_identity
trap faturas_close_nonpci EXIT
faturas_open_nonpci
faturas_bootstrap_nonpci
repository="$(PYTHONPATH=labs python3 -Bc 'from check_config import origin_url; print(origin_url())')"
sed -e "s|NONPCI_EKS_ARN|$faturas_nonpci_cluster_arn|g" -e "s|GIT_REPOSITORY|$repository|g" \
  workflow-plane/argocd/nonpci/bootstrap/registration.yaml | hub apply -f -
uat_application uat-faturas-eso 2.15.0
hub -n argocd wait application/uat-faturas-eso --for=jsonpath='{.status.health.status}'=Healthy --timeout=15m
uat_application uat-faturas
faturas_nonpci_exec -n faturas wait secretstore/faturas-ssm externalsecret/faturas-runtime \
  --for=condition=Ready --timeout=5m
faturas_nonpci_exec -n faturas rollout status deployment/faturas --timeout=15m
```

## Resultado esperado

O serviço `faturas` fica pronto no Non-PCI. A readiness confirma acesso ao Aurora e ao bucket. Para a demo, faça duas compras no cartão A, uma no B e feche a fatura do A. O total na tela e o PDF devem corresponder apenas às compras do A.

Para abrir a interface sem expor o serviço, mantenha a sessão de apoio em um terminal e acesse `http://127.0.0.1:8080` no mesmo computador. Use os helpers abaixo no terminal da sessão autorizada:

```bash
source labs/uat.sh
source labs/faturas-private.sh
uat_connect 22
trap faturas_close_nonpci EXIT
faturas_open_nonpci
faturas_nonpci_exec -n faturas port-forward --address 127.0.0.1 service/faturas 8080:80
```

A credencial administrativa gerenciada do Aurora é usada no laboratório descartável para o init do schema. Uma implantação real deve usar um login de aplicação separado, com permissões limitadas, e migração com identidade própria.

## Desmontagem

Remova a entrega GitOps e confirme que a aplicação parou de usar o banco e o bucket. Remova a stack de bootstrap de identidade antes de destruir o Non-PCI. Siga o [teardown da UAT](apoio/teardown-uat.md) na ordem inversa, com autorização e revisão de cada plano.
