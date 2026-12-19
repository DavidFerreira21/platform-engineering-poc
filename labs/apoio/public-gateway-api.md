# Publicar as interfaces do lab com Gateway API

## Objetivo

Usar a mesma `GatewayClass` do EKS Auto Mode para substituir as entradas de demonstração do Hub, PCI e Non-PCI. Esta etapa não publica serviços do Management nem modifica a ingestão OTLP. A entrada privada de leitura do Management é independente.

## O que será feito

A publicação é **opcional e manual** até o primeiro aceite na AWS. Não está no `make all`. O Gateway provisiona um ALB HTTPS com custo. Faturas e Ping permanecem privadas até escolher publicá-las. Use apenas dados fictícios, não abra interfaces de administração anonimamente e encerre a exposição no mesmo ciclo. O Argo Workflows continua com autenticação `client`; para essa interface, o renderizador exige CIDRs públicos restritos.

| Alvo | Cluster | Namespace | Backend | Saúde |
| --- | --- | --- | --- | --- |
| `argo-workflows` | Hub | `argo-workflows` | `argo-workflows-server:2746` HTTPS | `/` |
| `faturas` | Spoke PCI | `faturas` | `faturas:80` HTTP | `/ready` |
| `ping` | Spoke Non-PCI | `ping` | `ping:80` HTTP | `/healthz` |

### 1. Conferir os pré-requisitos

Use o contexto do cluster correto e uma sessão AWS temporária da conta correspondente. Confirme identidade, região, custo e autorização. A publicação exige o [Gateway API habilitado no EKS Auto Mode](https://docs.aws.amazon.com/eks/latest/userguide/auto-configure-gateway-api.html), as CRDs padrão e AWS em `v1` e a classe `eks-auto-alb` com controller `eks.amazonaws.com/gateway-alb`. A classe só define o controller e não abre nenhuma rota por si.

Para chegar aos clusters privados, use o [acesso administrativo da Spoke](spoke-apps-alb.md). Os comandos abaixo usam `k` como uma função do operador: `hub` para Argo Workflows, `uat_workload_kubectl pci` para Faturas e `uat_workload_kubectl nonpci` para Ping. Inicialize a sessão correspondente antes de usar a função.

```bash
k get gatewayclass eks-auto-alb
k wait gatewayclass/eks-auto-alb --for=condition=Accepted --timeout=90s
k get crd gateways.gateway.networking.k8s.io \
  httproutes.gateway.networking.k8s.io \
  loadbalancerconfigurations.gateway.k8s.aws \
  targetgroupconfigurations.gateway.k8s.aws
```

Escolha um certificado ACM **já existente na conta e região do ALB**, com nome correspondente ao hostname que será usado pelo cliente. O lab aceita certificado próprio importado: nesse caso, o cliente precisa confiar na autoridade correspondente. Use sub-redes públicas com rota ativa ao Internet Gateway e tag `kubernetes.io/role/elb=1` em AZs distintas. Para as apps da Spoke, aproveite a validação de sub-redes do lab existente (`spoke_alb_subnets`). Não envie credenciais usando verificação TLS desativada.

### 2. Renderizar e conferir antes de publicar

Exemplo de uma publicação por vez. Preencha as variáveis com os valores conferidos da conta e do cluster. O renderizador só escreve o manifesto na saída padrão: alvo, certificado, sub-redes e CIDRs são explícitos.

```bash
render() {
  python3 labs/render-public-gateway.py "${target:?}" \
    --certificate-arn "${cert_arn:?}" \
    --subnet "${subnet_a:?}" --subnet "${subnet_b:?}" --cidr "${allowed_cidr:?}"
}
render
render | k apply --dry-run=server -f -
```

O teste acima confere apenas admissão e schema. Ele não confirma que a AWS aceitou TLS, listeners ou target groups. Para migrar um Ingress existente, teste o substituto em janela curta autorizada. Não deixe ambos ligados após o aceite; se abortar, remova **só** o Gateway novo. O `make argo-ui` e o `make apps-ui` ainda são o caminho legado; não os execute sobre o mesmo destino depois da troca.

### 3. Publicar e validar

Após revisar cada publicação, aplique no destino correto e aguarde. O recurso compartilhado da plataforma é a classe; cada alvo recebe Gateway, política de listener e rota próprios.

```bash
render | k apply -f -
name="${target:?}-gateway-ui"
k -n "${target:?}" wait "gateway/$name" --for=condition=Programmed --timeout=8m
k -n "$target" get httproute "$name" -o json | jq -e '
  any(.status.parents[]?;
    any(.conditions[]; .type=="Accepted" and .status=="True") and
    any(.conditions[]; .type=="ResolvedRefs" and .status=="True"))'
k -n "$target" get gateway "$name" -o jsonpath='{.status.addresses[0].value}{"\n"}'
```

Use o DNS retornado para criar o apontamento do hostname coberto pelo certificado, ou teste com `curl --connect-to "nome-do-certificado:443:DNS-do-ALB:443"` e a URL HTTPS do nome do certificado. Se o certificado for de laboratório, forneça a CA com `--cacert`. Confirme que o alvo saudável responde, que o Ping volta `pong` em `/healthz`, que Faturas abre em `/` e responde em `/ready`, ou que o Argo exige sessão para consultar a API. Se um CIDR foi restringido, valide também que outra origem não alcança o listener.

## Resultado esperado e limpeza

Cada destino tem uma rota HTTPS própria, sem mudar os Services. Confirme saúde, TLS e autenticação antes de retirar o Ingress anterior. Para as apps, use o [procedimento legado de remoção](spoke-apps-alb.md#desmontar); para o Argo Workflows, execute **só** a [remoção da interface legada](../../workflow-plane/argo-workflows/teardown.md#1-remover-o-endpoint-público-e-conferir-consumidores), sem desmontar o serviço.

Para remover a publicação nova, primeiro remova a rota, depois o Gateway com o controller ainda presente e, por último, as configurações AWS. Confira a ausência do ALB no ELBv2 antes de desmontar o cluster. Não remova finalizers nem a classe compartilhada durante essa limpeza.

```bash
k -n "$target" delete httproute "$name" --ignore-not-found --wait --timeout=5m
k -n "$target" delete gateway "$name" --ignore-not-found --wait --timeout=10m
k -n "$target" delete loadbalancerconfiguration,targetgroupconfiguration "$name" --ignore-not-found
```

Referências: [Gateway API no EKS Auto Mode](https://docs.aws.amazon.com/eks/latest/userguide/auto-configure-gateway-api.html), [LoadBalancerConfiguration](https://kubernetes-sigs.github.io/aws-load-balancer-controller/latest/guide/gateway/loadbalancerconfig/), [TargetGroupConfiguration](https://kubernetes-sigs.github.io/aws-load-balancer-controller/latest/guide/gateway/targetgroupconfig/).
