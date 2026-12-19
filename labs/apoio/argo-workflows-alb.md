# Acesso ao Argo Workflows pelo Gateway do Hub

## Objetivo

Abrir a interface por HTTPS no DNS de um ALB público do Hub descartável, sem domínio próprio. O [acesso local](argo-workflows.md#3-acessar-a-interface-web) continua disponível.

## O que será feito

O `make all` executa esta publicação após a Etapa 04 e antes da primeira aprovação da UAT. Para publicar separadamente depois da Etapa 02, execute `make argo-ui` na raiz com a sessão SSO ativa e a revisão publicada. A operação importa um certificado autoassinado no ACM e registra uma Application separada para o Argo CD reconciliar o Gateway e a HTTPRoute versionados. O ALB e os IPv4 públicos geram custo enquanto existirem. A tela de login ficará exposta à internet. Autorize a publicação somente no lab. Não execute se houver outra publicação em andamento.

## Por que fizemos assim

O [EKS Auto Mode](https://docs.aws.amazon.com/eks/latest/userguide/auto-configure-gateway-api.html) cria o ALB com listener HTTPS 443 e encaminha HTTPS para o Service interno na porta 2746. A autenticação continua em `client`. O Gateway aplica o ARN do ACM ao listener e aceita rotas apenas no namespace `argo-workflows`. O EKS gerencia o balanceador nas sub-redes públicas tagueadas do Hub. Nada muda na publicação opcional de Faturas e Ping. Se a publicação falhar, o `make all` para antes da Etapa 13. Corrija a causa, repita `make argo-ui` e continue com `make uat app-infra faturas observability-uat`.

## 1. Conferir o Hub e habilitar Gateway API

<!-- make:up -->
```bash
source labs/hub.sh
hub_connect
revision="$(hub_release_revision)"
command -v openssl
hub -n argo-workflows rollout status deployment/argo-workflows-server --timeout=90s
hub -n argo-workflows get service argo-workflows-server
legacy_ingress="$(hub -n argo-workflows get ingress argo-workflows-ui --ignore-not-found -o name)"
legacy_app="$(hub -n argocd get application argo-workflows-ui --ignore-not-found -o name)"
if [[ -n "$legacy_ingress$legacy_app" && "${ARGO_UI_MIGRATION:-0}" != 1 ]]; then
  echo 'A publicação legada continua ativa. Leia a migração no guia e use ARGO_UI_MIGRATION=1 somente para o corte.' >&2
  exit 1
fi

# O provider Terraform ainda não configura a Gateway API. Não mude o dono de CRDs existentes.
gateway_crds="$(aws_hub eks describe-cluster --name platform-hub --output json |
  jq -r '.cluster.kubernetesNetworkConfig.elasticLoadBalancing.gatewayApi.crds.managed | tostring')"
case "$gateway_crds" in
  null)
    manage_gateway_crds=true
    existing_gateway_crds="$(hub get crd gatewayclasses.gateway.networking.k8s.io \
      gateways.gateway.networking.k8s.io httproutes.gateway.networking.k8s.io --ignore-not-found -o name)"
    if [[ -n "$existing_gateway_crds" ]]; then
      manage_gateway_crds=false
    fi
    update_id="$(aws_hub eks update-cluster-config --name platform-hub \
      --kubernetes-network-config "{\"elasticLoadBalancing\":{\"enabled\":true,\"gatewayApi\":{\"crds\":{\"managed\":$manage_gateway_crds}}}}" \
      --query update.id --output text)"
    update_status=InProgress
    for _ in {1..60}; do
      update_status="$(aws_hub eks describe-update --name platform-hub --update-id "$update_id" --query update.status --output text)"
      [[ "$update_status" == InProgress ]] || break
      sleep 10
    done
    [[ "$update_status" == Successful ]] || { echo "Atualização Gateway API: $update_status" >&2; exit 1; }
    ;;
  true|false) ;; # Mantém a configuração existente; a verificação abaixo exige CRDs v1.
  *) echo 'Estado inesperado dos CRDs de Gateway API.' >&2; exit 1 ;;
esac

for crd in gatewayclasses.gateway.networking.k8s.io gateways.gateway.networking.k8s.io \
  httproutes.gateway.networking.k8s.io loadbalancerconfigurations.gateway.k8s.aws \
  targetgroupconfigurations.gateway.k8s.aws; do
  for _ in {1..60}; do
    if hub get crd "$crd" -o json 2>/dev/null | jq -e 'any(.spec.versions[]; .name == "v1" and .served)' >/dev/null; then
      break
    fi
    sleep 5
  done
  hub get crd "$crd" -o json | jq -e 'any(.spec.versions[]; .name == "v1" and .served)' >/dev/null
  hub wait --for=condition=Established "crd/$crd" --timeout=90s
done
hub apply -f observability-plane/gateway/eks-auto-alb.yaml
hub wait --for=condition=Accepted gatewayclass/eks-auto-alb --timeout=3m
```

## 2. Preparar o certificado no ACM

O nome interno `argo-workflows.lab` identifica o certificado. Reutilize somente o certificado importado pelo lab, com a tag esperada. Se houver duplicidade, revise os ARNs antes de continuar. Certificados importados exigem [renovação manual](https://docs.aws.amazon.com/acm/latest/userguide/import-reimport.html). A chave temporária é removida ao sair do bloco, inclusive em caso de erro.

<!-- make:up -->
```bash
cert_arn="$(aws_hub acm list-certificates --output json | jq -er '
  [.CertificateSummaryList[] | select(.DomainName == "argo-workflows.lab")] |
  if length > 1 then error("Certificados duplicados no ACM") else .[0].CertificateArn // "" end')"
if [[ -z "$cert_arn" ]]; then
  cert_arn="$(
    set -eu
    umask 077
    tmp="$(mktemp -d)"
    trap 'rm -f "$tmp/key.pem" "$tmp/cert.pem"; rmdir "$tmp"' EXIT
    openssl req -x509 -newkey rsa:2048 -nodes -sha256 -days 365 \
      -subj /CN=argo-workflows.lab -addext subjectAltName=DNS:argo-workflows.lab \
      -addext basicConstraints=critical,CA:FALSE -addext extendedKeyUsage=serverAuth \
      -keyout "$tmp/key.pem" -out "$tmp/cert.pem"
    aws_hub acm import-certificate --certificate "fileb://$tmp/cert.pem" \
      --private-key "fileb://$tmp/key.pem" --tags Key=Name,Value=argo-workflows-ui-lab \
      --query CertificateArn --output text
  )"
fi
aws_hub acm list-tags-for-certificate --certificate-arn "$cert_arn" |
  jq -e 'any(.Tags[]; .Key=="Name" and .Value=="argo-workflows-ui-lab")'
aws_hub acm describe-certificate --certificate-arn "$cert_arn" |
  jq -e '.Certificate | .Type=="IMPORTED" and .Status=="ISSUED"'
cert="$(aws_hub acm get-certificate --certificate-arn "$cert_arn" --query Certificate --output text)"
openssl x509 -checkend 86400 -noout -fingerprint -sha256 <<< "$cert"
```

## 3. Sincronizar e obter o endereço

<!-- make:up -->
```bash
argo_gateway_application() {
  sed -e "s|HUB_EKS_ARN|${hub_arn:?}|g" -e "s|CERTIFICATE_ARN|${cert_arn:?}|g" \
      -e "s|targetRevision: main$|targetRevision: ${revision:?}|g" \
      workflow-plane/argocd/hub/catalog/argo-workflows/argo-workflows-gateway-ui.yaml
}
if [[ -n "${BACKSTAGE_CERTIFICATE_ARN:-}" ]]; then
  argo_gateway_application |
    python3 labs/add-backstage-listener-cert.py "$BACKSTAGE_CERTIFICATE_ARN" | hub apply -f -
else
  # Prevent a routine argo-ui rerun from silently removing a certificate in use.
  backstage_route="$(hub -n argo-workflows get httproute backstage --ignore-not-found -o name)"
  if [[ -n "$backstage_route" ]]; then
    echo 'Backstage está ligado ao Gateway. Informe BACKSTAGE_CERTIFICATE_ARN ou retire a rota primeiro.' >&2
    exit 1
  fi
  argo_gateway_application | hub apply -f -
fi
hub -n argocd wait --for="jsonpath={.status.sync.revision}=$revision" application/argo-workflows-gateway-ui --timeout=3m
hub -n argocd wait --for=jsonpath='{.status.sync.status}'=Synced application/argo-workflows-gateway-ui --timeout=3m
hub -n argocd wait --for=jsonpath='{.status.health.status}'=Healthy application/argo-workflows-gateway-ui --timeout=8m
hub -n argo-workflows wait --for=condition=Programmed gateway/argo-workflows-gateway-ui --timeout=10m
host="$(hub -n argo-workflows get gateway argo-workflows-gateway-ui -o jsonpath='{.status.addresses[0].value}')"
# O certificado é autoassinado. Confira a chave pública do ACM antes de anunciar a URL.
pin="$(openssl x509 -pubkey -noout <<< "$cert" | openssl pkey -pubin -outform DER |
  openssl dgst -sha256 -binary | openssl base64 -A)"
curl --insecure --pinnedpubkey "sha256//$pin" --fail --silent --show-error \
  --max-time 10 --retry 36 --retry-all-errors --retry-delay 5 --retry-max-time 240 \
  --output /dev/null "https://${host:?}/"
printf 'Argo Workflows: https://%s\n' "${host:?}"
printf '%s\n' 'Confira a impressão SHA-256 no navegador antes do login. Para gerar o Bearer, consulte labs/apoio/argo-workflows.md.'
```

Para anexar o Backstage ao mesmo listener HTTPS, veja [Backstage no Gateway do Hub](backstage-gateway.md).

## Migração de um Hub que ainda publica por Ingress

1. Execute `ARGO_UI_MIGRATION=1 make argo-ui` explicitamente. O Ingress continua intacto enquanto o novo endereço é verificado. Pode haver dois ALBs, ambos com custo, durante o corte.
2. Confira a impressão digital e o login por token no novo endereço. Somente então, depois de verificar que a Application legada gerencia apenas a entrada, remova o legado com `hub -n argocd delete application argo-workflows-ui --wait=true --timeout=10m`. Confira que o Ingress e o DNS antigo sumiram do inventário AWS. Se o Ingress estiver órfão, revise o owner antes de excluir.
3. Se a verificação falhar, mantenha o Ingress intacto e remova apenas a nova entrada conforme o teardown abaixo. Não deixe ambos rodando depois do corte ou do rollback.

## Resultado esperado

O DNS pode aparecer antes de o destino estar saudável. O comando aguarda a resposta HTTPS e verifica a chave pública do ACM sem enviar credenciais. O navegador vai alertar sobre a assinatura e o nome do certificado. Antes de usar o [token temporário](argo-workflows.md#3-acessar-a-interface-web), compare a impressão SHA-256 do certificado no navegador com a exibida pelo ACM no passo 2. Se divergir ou não puder verificar, use o port-forward.

Se não houver hostname, confira as condições do Gateway e da rota. Para `OperationNotPermitted`, guarde o Request ID e consulte o suporte AWS. A criação manual de um ALB não comprova que a chamada do EKS será aceita.

```bash
hub -n argocd describe application argo-workflows-gateway-ui
hub -n argo-workflows describe gateway argo-workflows-gateway-ui
hub -n argo-workflows describe httproute argo-workflows-gateway-ui
```

## Limpar o exercício

Siga a [remoção da interface pública](../../workflow-plane/argo-workflows/teardown.md#1-remover-o-endpoint-público-e-conferir-consumidores) mesmo após uma falha parcial. O certificado pode ser reutilizado nas próximas montagens.
