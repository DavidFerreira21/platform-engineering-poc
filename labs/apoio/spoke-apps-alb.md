# Publicar Faturas e Ping por ALB (opcional)

> Este é o fluxo legado e opcional (`make apps-ui`), fora de `make all`. O Lab 16 prepara somente a GatewayClass. Para avaliar a migração, veja [Gateway API para as interfaces do lab](public-gateway-api.md). O fluxo opcional mantém o Ingress até o aceite na AWS.

## Objetivo

Abrir **Faturas** do EKS PCI e a página de **Ping** do EKS Non-PCI pelo navegador, usando o DNS de dois ALBs públicos do EKS Auto Mode. As APIs dos clusters e os pods continuam privados. Os Services continuam sendo ClusterIP. Use somente os dados fictícios da POC; esse exercício não é atestado de conformidade PCI.

## Pré-requisitos e custo

Conclua a [Etapa 22](../22-uat-faturas.md) na revisão publicada. A stack Network precisa ter criado as três sub-redes públicas dos ALBs e publicado os IDs no GitOps Bridge. A criação dos dois ALBs e seus IPv4 públicos custa enquanto estiverem ligados. A publicação não roda no `make all`.

**Exceção do lab descartável:** os listeners HTTPS dos ALBs usam `0.0.0.0/0` por padrão. Enquanto estiverem no ar, qualquer pessoa que tenha o endereço pode alcançar as telas, sem login. Use só dados fictícios, publique apenas durante o teste e desmonte no mesmo ciclo. As APIs privadas do PCI e do Non-PCI, os pods, o bucket e o banco não são abertos por essa configuração. Para uma execução mais restrita, `SPOKE_ALB_CIDRS` aceita até dez CIDRs IPv4 públicos de `/24` a `/32`.

Se já existir um certificado ACM apropriado na conta UAT em `us-east-1`, use `SPOKE_ALB_CERT_ARN`. Se não, a etapa importa um certificado autoassinado de laboratório ou reutiliza o certificado com a tag esperada. O perfil do operador UAT precisa ler SSM e metadados das sub-redes/rotas e do ACM; a importação padrão precisa também de permissão no ACM. Os comandos do lab não imprimem chave privada.

## Publicar e abrir

O operador aplica as classes de Ingress (cada uma restrita ao namespace correto) usando o relay de administração existente. O Argo CD local sincroniza **só** os Ingresses a partir do Git. Cada Ingress expõe HTTPS; o ALB encaminha HTTP para os pods privados e usa `/ready` ou `/healthz` para verificar os alvos. O Argo do Hub não registra esses clusters.

<!-- make:up -->
```bash
source labs/uat.sh
source labs/workload-private.sh
source labs/spoke-apps-alb.sh
command -v openssl >/dev/null || { echo "Instale openssl antes de publicar." >&2; exit 1; }
cidrs="$(spoke_alb_cidrs)"
uat_connect 22
uat_ready contoso-bank-uat-network
uat_ready contoso-bank-uat-eks
for app in uat-faturas uat-ping; do
  uat_management -n argocd wait "application/$app" \
    --for='jsonpath={.status.health.status}=Healthy' --timeout=5m
done
subnets="$(spoke_alb_subnets)"
cert_arn="$(spoke_alb_certificate)"
repository="$(PYTHONPATH=labs python3 -Bc 'from check_config import origin_url; print(origin_url())')"
spoke_alb_publish faturas pci "$repository" "$cert_arn" "$subnets" "$cidrs"
spoke_alb_publish ping nonpci "$repository" "$cert_arn" "$subnets" "$cidrs"
spoke_alb_check faturas pci "$cert_arn"
spoke_alb_check ping nonpci "$cert_arn"
```

Resultado esperado: duas URLs HTTPS. A home de Faturas abre no PCI e a página `Ping: pong` no Non-PCI. O teste automático espera o alvo responder e confere a chave pública do certificado recuperado do ACM por pin; não envia credenciais. No DNS bruto do ALB, o navegador pode alertar por certificado autoassinado e/ou por divergência de nome. Confira a impressão SHA-256 emitida no terminal antes de prosseguir; se não puder verificar, use o port-forward do lab. Para HTTPS sem aviso, use DNS próprio apontando para o ALB e certificado ACM público correspondente.

## Desmontar

Com o Hub e os dois EKS ainda ativos, remova as Applications de publicação no Argo da Spoke e aguarde a exclusão dos Ingresses, inclusive finalizers. Só então retire as classes.

```bash
source labs/uat.sh
source labs/workload-private.sh
source labs/spoke-apps-alb.sh
uat_connect 22
spoke_alb_remove faturas pci
spoke_alb_remove ping nonpci
```

Antes de destruir os EKS ou a VPC, consulte o ELBv2 da conta UAT. A lista de balanceadores dessa VPC de laboratório deve estar vazia. Se não estiver, aguarde e confira os eventos, sem apagar balanceadores de outros ambientes.

```bash
vpc="$(uat ssm get-parameter --name /platform/contoso-bank/uat/network/vpc-id --query Parameter.Value --output text)"
uat elbv2 describe-load-balancers --query "LoadBalancers[?VpcId=='${vpc:?}'].{Nome:LoadBalancerName,DNS:DNSName}"
```

Não remova finalizers à força. O certificado não é removido automaticamente; pode ser reutilizado ou excluído à parte, depois de conferir que nenhum ALB o usa. Siga o [teardown da UAT](teardown-uat.md).

**Referência:** [IngressClass e ALB no EKS Auto Mode](https://docs.aws.amazon.com/eks/latest/userguide/auto-configure-alb.html).
