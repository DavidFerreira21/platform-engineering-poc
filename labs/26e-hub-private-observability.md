# Etapa 26e — Consulta privada e dashboards da Spoke

## Objetivo

Consultar Loki e Tempo do Management UAT no Grafana central. A leitura cruza as contas somente por PrivateLink e não publica a ingestão. Entregamos os dashboards Ping Pong e Faturas com o datasource Loki já vinculado.

## O que será feito

`Grafana → VPC Hub → Resource Endpoint → Resource Gateway UAT → ALB interno (Gateway API) → proxy de leitura → Loki/Tempo`.

Não criamos NLB, VPC peering, Transit Gateway ou service network. A Spoke compartilha **uma Resource Configuration `SINGLE`** com a conta do Hub via RAM. O destino dela é o DNS privado do ALB interno (alcançado na VPC UAT); os clientes no Hub usam um hostname separado coberto pelo certificado ACM. O CNAME privado no Hub aponta para o DNS regional do Resource Endpoint, nunca para o DNS do ALB UAT.

Fora de `make all`: ALB, Grafana, Endpoint e processamento podem cobrar enquanto ativos. Revise as duas contas, perfis, orçamento e estado antes de autorizar qualquer apply.

### Preparar o padrão Gateway API

Use a [GatewayClass](../observability-plane/gateway/eks-auto-alb.yaml) em Hub, Management, PCI e Non-PCI quando cada cluster precisar de Gateway. Criar a classe por si só não publica aplicações; criar um Gateway pode criar um ALB. Nesta etapa apenas o Management recebe Gateway e Route, ambos internos.

O provider AWS 6.74.0 não expõe a opção Gateway API do EKS. Com CLI AWS recente, confirme que o EKS Auto Mode e o Elastic Load Balancing estão ativos, que a versão suporta Gateway API, que as sub-redes estão etiquetadas e que não há outro dono dos CRDs. A seguinte alteração é **opt-in**, apenas se o campo ainda estiver ausente; em um cluster que já usa CRDs gerenciados por outro responsável, conserve o ownership e leia os pré-requisitos da [AWS](https://docs.aws.amazon.com/eks/latest/userguide/auto-configure-gateway-api.html) para o modo não gerenciado. Não sobreponha a configuração existente.

```bash
aws sts get-caller-identity --profile "$UAT_PROFILE"
aws eks describe-cluster --profile "$UAT_PROFILE" --region "$LAB_REGION" --name "$MANAGEMENT_CLUSTER" \
  --query 'cluster.{Version:version,AutoMode:computeConfig.enabled,ELB:kubernetesNetworkConfig.elasticLoadBalancing}'
# Se Gateway API ainda não foi habilitada e o ownership foi revisado:
aws eks update-cluster-config --profile "$UAT_PROFILE" --region "$LAB_REGION" --name "$MANAGEMENT_CLUSTER" \
  --kubernetes-network-config '{"elasticLoadBalancing":{"enabled":true,"gatewayApi":{"crds":{"managed":true}}}}'
```

Aguarde a atualização ser bem-sucedida. Confira no contexto do Management que `GatewayClass`, `Gateway`, `HTTPRoute` e extensões AWS são servidos em `v1`. Use o mesmo padrão nos outros EKS, com seus próprios profiles e contextos, quando necessário. **O Ingress existente de Workflows, Faturas e Ping não é migrado por este lab**. Uma migração futura precisa preservar autenticação (admin), fazer teste da entrada substituta e remover o Ingress antigo; não adicione aqui uma segunda entrada pública.

### Configurar o leitor e criar o Gateway privado

Use um segredo **já existente** no Secrets Manager da UAT, com JSON de campos `username` e `password` (senha forte e aleatória). O leitor é exclusivo do Grafana; o script materializa apenas o hash bcrypt no Secret do proxy. Restrinja o acesso por IAM ao ARN do segredo, por RBAC ao Secret do proxy e por permissão de Grafana aos usuários autorizados. Não cole senhas em comandos, YAMLs ou Terraform. Use ACM com certificado válido para `READ_HOSTNAME` na conta/região UAT. Se for um certificado de laboratório importado, passe o certificado da CA ou de confiança para o datasource com `--ca`. Não desative a verificação TLS. Não é preciso comprar domínio para um hostname privado com certificado de laboratório.

```bash
kubectl --context "$MANAGEMENT_CONTEXT" apply -f observability-plane/gateway/eks-auto-alb.yaml
kubectl --context "$MANAGEMENT_CONTEXT" wait --for=condition=Accepted gatewayclass/eks-auto-alb --timeout=3m
python3 labs/observability-hub.py --profile "$UAT_PROFILE" --account "$UAT_ACCOUNT" --region "$LAB_REGION" \
  proxy --cluster "$MANAGEMENT_CLUSTER" --context "$MANAGEMENT_CONTEXT" --secret-arn "$READ_SECRET_ARN"
kubectl --context "$MANAGEMENT_CONTEXT" apply -f observability-plane/spoke/uat/private-read/proxy.yaml
```

Exporte `READ_SOURCE_RANGES` como o array JSON de CIDRs privados emitido em `uat_management_cidrs` pelo Terraform. Exporte `READ_ALB_SUBNETS` como array JSON de objetos `{"identifier":"subnet-..."}` das mesmas sub-redes Management, e informe `READ_HOSTNAME` e `READ_ACM_ARN`. Nunca use CIDR público. Guarde os manifests renderizados fora do repo para a limpeza.

```bash
: "${READ_SOURCE_RANGES:?}" "${READ_ALB_SUBNETS:?}" "${READ_HOSTNAME:?}" "${READ_ACM_ARN:?}" "${GATEWAY_RENDERED:?}"
envsubst '${READ_SOURCE_RANGES} ${READ_ALB_SUBNETS} ${READ_HOSTNAME} ${READ_ACM_ARN}' \
  < observability-plane/spoke/uat/private-read/gateway.yaml.tpl > "$GATEWAY_RENDERED"
kubectl --context "$MANAGEMENT_CONTEXT" apply --dry-run=server -f "$GATEWAY_RENDERED"
kubectl --context "$MANAGEMENT_CONTEXT" apply -f "$GATEWAY_RENDERED"
kubectl --context "$MANAGEMENT_CONTEXT" -n observability wait --for=condition=Programmed gateway/uat-observability-read --timeout=12m
kubectl --context "$MANAGEMENT_CONTEXT" -n observability get gateway uat-observability-read -o jsonpath='{.status.addresses[0].value}'
```

### Conectar as duas contas e publicar os dashboards

Na raiz Terraform do Lab 26d, configure `private_read` com o DNS real do ALB e o hostname do certificado. Para contas fora do mesmo compartilhamento Organizations, a opção `accept_ram_invite` aceita o convite apenas na conta do Hub. Revise o plano, incluindo as sub-redes privadas, a SG do endpoint restrita à do Grafana, a conta destinatária RAM e a associação do workspace à VPC. **Mantenha o caminho HTTPS do Hub para o AMP e STS** via egress existente autorizado ou endpoints explicitamente aprovados; o anexo VPC muda o caminho das fontes. Esta raiz não cria NAT e não abre acesso de entrada no workspace.

```bash
terraform plan -var-file="$LAB_TFVARS" -out="$LAB_PLAN_FILE"
# Somente após aprovação do plano acima:
terraform apply "$LAB_PLAN_FILE"
aws ec2 describe-vpc-endpoint-associations --profile "$HUB_PROFILE" --region "$LAB_REGION" \
  --vpc-endpoint-ids "$(terraform output -raw resource_endpoint_id)" \
  --query 'VpcEndpointAssociations[].{Status:AssociatedResourceAccessibility,DNS:DnsEntry.DnsName}'
```

Só prossiga se a associação estiver `Accessible`. Use o DNS **regional** retornado pela API como `endpoint_dns` no mesmo arquivo de variáveis. Revise e aplique novo plano explícito para criar a zona privada do Hub e o CNAME. Na raiz do repositório, sincronize os datasources e dashboards. `--secret-profile` usa a sessão SSO da UAT só para recuperar a credencial; as chamadas Grafana usam a conta do Hub.

```bash
python3 labs/observability-hub.py --profile "$HUB_PROFILE" --account "$HUB_ACCOUNT" --region "$LAB_REGION" \
  grafana --workspace "$GRAFANA_WORKSPACE_ID" --hostname "$READ_HOSTNAME" \
  --secret-profile "$UAT_PROFILE" --secret-arn "$READ_SECRET_ARN"
```

### Aceite mínimo

1. Repita a consulta do AMP de 26d. Confirme, no Hub, que o hostname resolve para o endpoint e que o Grafana abre Loki e Tempo por HTTPS, com certificado verificado. Use `--ca` no provisionamento se houver CA de laboratório.
2. De um cliente autorizado na VPC UAT Management, use o mesmo hostname de TLS e o ALB interno como destino com `curl --connect-to`. Sem credencial, `GET /loki/api/v1/labels` deve devolver 401. Com a credencial (use `curl --user "$READ_USER"` para pedir a senha sem passá-la na linha de comando), a consulta retorna 200 e uma tentativa de `POST /loki/api/v1/push` **com corpo vazio** retorna 404. Não use `-k`. A SG do Resource Endpoint só aceita tráfego da SG do workspace; não abra exceção para executar o teste de fora.
3. Abra **Ping Pong | UAT** e **Faturas | UAT** pelos links emitidos. Use o [marcador do Ping](apoio/observability-uat.md#conferir-persistência-e-distinguir-os-logs-do-ping), as sondas do Faturas e um trace sintético conhecido. O Ping não tem logs de acesso próprios; Faturas não tem evidência de traces de negócio. Sem dados no intervalo não significa sucesso nem falha.

### Desmontar

Use o mesmo state: revise um plano removendo primeiro `endpoint_dns` e `private_read`, garantindo que a associação do workspace, DNS e endpoint consumidor sejam removidos antes da Resource Configuration e do Resource Gateway. Depois remova o Gateway/HTTPRoute do Management e aguarde a exclusão do ALB antes de remover proxy e Secret. Revise a destruição do restante da raiz, incluindo o Grafana, antes do teardown normal da UAT/Hub. Não remova a GatewayClass se houver outros Gateways, nem o certificado ou segredo se forem compartilhados.

## Resultado esperado

Os três sinais são consultáveis no Hub e os dois dashboards ficam disponíveis. A validação AWS precisa ser registrada após o ensaio. O Lab 27 é um ensaio opcional de falha e não faz parte desta configuração; a validação do isolamento PCI e de PROD continua em sua trilha.
