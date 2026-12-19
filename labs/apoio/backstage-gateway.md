# Backstage no Gateway do Hub

O Backstage pode ter um endereço público no **mesmo ALB e listener HTTPS** do Argo Workflows. Uma rota com hostname próprio encaminha para o Service interno no namespace `backstage`; a rota original do Argo, o certificado padrão e a política do listener continuam iguais. O Service usa HTTP só dentro do Hub, com a configuração do target group aplicada somente ao Backstage. Não há um segundo ALB.

O modo público é opcional e fica fora de `make all`. O visitante continua exclusivo do [teste local](../../experience-layer/backstage/README.md). No Gateway o login GitHub só aceita o usuário cadastrado; o Golden Path continua sendo prévia, sem criar PR, stack ou recurso AWS.

## Preparar a publicação

- Use um Hub de lab já ativo, com `make argo-ui` e o Gateway `Programmed`.
- Escolha um hostname próprio para o Backstage, por exemplo `backstage.lab.example.com`. O DNS vai apontar para o ALB do Hub. Use um certificado ACM válido para esse nome, na conta e região do Hub. O certificado autoassinado do Argo não cobre o Backstage. Não desligue a verificação TLS.
- Cadastre um GitHub OAuth App com homepage `https://<hostname>` e callback `https://<hostname>/api/auth/github/handler/frame`. Guarde as credenciais fora do Git.
- Execute manualmente **Publish Backstage lab image** na `main` e use a referência com digest que aparece no resumo da execução. Se a imagem estiver privada no GHCR, configure um Secret de leitura do registro no namespace `backstage` e passe seu nome em `BACKSTAGE_PULL_SECRET`. Não mude a visibilidade do pacote apenas para contornar a autenticação.
- Crie o namespace dedicado `backstage` e o Secret `backstage-oauth` nele por um canal seguro. As cinco chaves exigidas são `github-client-id`, `github-client-secret`, `backend-secret`, `github-user-id` (ID numérico da conta autorizada) e `github-user-name` (nome do usuário no catálogo). Não passe valores de segredo pelo histórico do shell.

## Anexar a rota

Defina `BACKSTAGE_HOST`, `BACKSTAGE_IMAGE` (referência completa com `@sha256:`) e `BACKSTAGE_CERTIFICATE_ARN`. Primeiro valide os manifestos no destino correto. Este procedimento não cria Hub, VPC, cluster ou conta.

```bash
set -euo pipefail
source labs/hub.sh
hub_connect
hub -n argo-workflows wait gateway/argo-workflows-gateway-ui --for=condition=Programmed --timeout=60s
hub get namespace backstage
hub -n backstage get secret backstage-oauth -o name
hub get crd referencegrants.gateway.networking.k8s.io targetgroupconfigurations.gateway.k8s.aws
aws_hub acm describe-certificate --certificate-arn "${BACKSTAGE_CERTIFICATE_ARN:?}" \
  --query Certificate.Status --output text | grep -qx ISSUED
render() {
  args=(--host "${BACKSTAGE_HOST:?}" --image "${BACKSTAGE_IMAGE:?}")
  if [[ -n "${BACKSTAGE_PULL_SECRET:-}" ]]; then
    args+=(--pull-secret "$BACKSTAGE_PULL_SECRET")
  fi
  python3 labs/render-backstage-gateway.py "${args[@]}"
}
render | hub apply --dry-run=server -f -
BACKSTAGE_CERTIFICATE_ARN="${BACKSTAGE_CERTIFICATE_ARN:?}" make argo-ui
render | hub apply -f -
hub -n backstage rollout status deployment/backstage --timeout=5m
hub -n argo-workflows get httproute backstage -o json | jq -e '
  any(.status.parents[]?; .parentRef.name == "argo-workflows-gateway-ui" and
    any(.conditions[]; .type == "Accepted" and .status == "True") and
    any(.conditions[]; .type == "ResolvedRefs" and .status == "True"))'
hub -n argo-workflows get gateway argo-workflows-gateway-ui -o jsonpath='{.status.addresses[0].value}{"\n"}'
```

Aponte o hostname para o endereço retornado. Depois confira TLS e prontidão com `curl -fsS "https://${BACKSTAGE_HOST}/.backstage/health/v1/readiness"`. Abra o Backstage, entre com a conta autorizada e gere uma prévia de S3. Confirme que outra conta não entra, que o catálogo não abre sem sessão e que o Argo continua respondendo no endereço anterior. `Accepted` e `ResolvedRefs` sozinhos não comprovam TLS, saúde do ALB ou login.

## Desmontar

Remova somente a rota e os recursos do portal. O ALB do Argo permanece enquanto o Hub existir.

```bash
source labs/hub.sh
hub_connect
hub -n argo-workflows delete httproute backstage --ignore-not-found
hub -n backstage delete referencegrant,targetgroupconfiguration,service,deployment backstage --ignore-not-found
unset BACKSTAGE_CERTIFICATE_ARN
make argo-ui
```

Retire o apontamento DNS do portal e apague o Secret do namespace dedicado quando não precisar mais dele. Não apague um certificado ACM usado por outros serviços. O banco local do portal é descartável; a prévia não é um pedido persistido em Git.

Referências: [Gateway API no EKS Auto Mode](https://docs.aws.amazon.com/eks/latest/userguide/auto-configure-gateway-api.html), [certificados por listener](https://kubernetes-sigs.github.io/aws-load-balancer-controller/latest/guide/gateway/loadbalancerconfig/#certificates) e [GitHub OAuth no Backstage](https://backstage.io/docs/auth/github/provider/).
