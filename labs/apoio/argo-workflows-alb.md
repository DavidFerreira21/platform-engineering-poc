# Acesso ao Argo Workflows por ALB

> Para avaliar a migração desta entrada, veja [Gateway API para as interfaces do lab](public-gateway-api.md). A trilha existente permanece com Ingress até o aceite na AWS.

## Objetivo

Abrir a interface por HTTPS no DNS de um ALB público do Hub descartável, sem domínio próprio. O [acesso local](argo-workflows.md#3-acessar-a-interface-web) continua disponível.

## O que será feito

O `make all` executa esta publicação após a Etapa 04 e antes da primeira aprovação da UAT. Para publicar separadamente depois da Etapa 02, execute `make argo-ui` na raiz com a sessão SSO ativa e a revisão publicada. A operação importa um certificado autoassinado no ACM e registra uma Application separada no Argo CD. O ALB e os IPv4 públicos geram custo enquanto existirem. A tela de login ficará exposta à internet. Autorize a publicação somente no lab. Não execute se houver outra publicação em andamento.

## Por que fizemos assim

O [EKS Auto Mode](https://docs.aws.amazon.com/eks/latest/userguide/auto-configure-alb.html) cria o ALB com listener HTTPS 443 e encaminha HTTPS para o Service interno na porta 2746. A autenticação continua em `client`. A Application aplica o ARN do certificado na classe exclusiva do namespace. O Argo CD mantém o Ingress e o EKS gerencia o balanceador. Se a publicação falhar, o `make all` para antes da Etapa 13. Corrija a causa, repita `make argo-ui` e continue com `make uat app-infra faturas observability-uat`.

## 1. Conferir o Hub e a revisão

<!-- make:up -->
```bash
source labs/hub.sh
hub_connect
revision="$(hub_release_revision)"
command -v openssl
hub -n argo-workflows rollout status deployment/argo-workflows-server --timeout=90s
hub -n argo-workflows get service argo-workflows-server
hub get crd ingressclassparams.eks.amazonaws.com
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
sed -e "s|HUB_EKS_ARN|${hub_arn:?}|g" -e "s|CERTIFICATE_ARN|${cert_arn:?}|g" \
    -e "s|targetRevision: main$|targetRevision: ${revision:?}|g" \
    workflow-plane/argocd/hub/catalog/argo-workflows/argo-workflows-ui.yaml | hub apply -f -
hub -n argocd wait --for="jsonpath={.status.sync.revision}=$revision" application/argo-workflows-ui --timeout=3m
hub -n argocd wait --for=jsonpath='{.status.sync.status}'=Synced application/argo-workflows-ui --timeout=3m
hub -n argocd wait --for=jsonpath='{.status.health.status}'=Healthy application/argo-workflows-ui --timeout=8m
host="$(hub -n argo-workflows get ingress argo-workflows-ui -o jsonpath='{.status.loadBalancer.ingress[0].hostname}')"
# O certificado é autoassinado. Confira a chave pública do ACM antes de anunciar a URL.
pin="$(openssl x509 -pubkey -noout <<< "$cert" | openssl pkey -pubin -outform DER |
  openssl dgst -sha256 -binary | openssl base64 -A)"
curl --insecure --pinnedpubkey "sha256//$pin" --fail --silent --show-error \
  --max-time 10 --retry 36 --retry-all-errors --retry-delay 5 --retry-max-time 240 \
  --output /dev/null "https://${host:?}/"
printf 'Argo Workflows: https://%s\n' "${host:?}"
printf '%s\n' 'Confira a impressão SHA-256 no navegador antes do login. Para gerar o Bearer, consulte labs/apoio/argo-workflows.md.'
```

## Resultado esperado

O DNS pode aparecer antes de o destino estar saudável. O comando aguarda a resposta HTTPS e verifica a chave pública do ACM sem enviar credenciais. O navegador vai alertar sobre a assinatura e o nome do certificado. Antes de usar o [token temporário](argo-workflows.md#3-acessar-a-interface-web), compare a impressão SHA-256 do certificado no navegador com a exibida pelo ACM no passo 2. Se divergir ou não puder verificar, use o port-forward.

Se não houver hostname, confira a Application e os eventos. Para `OperationNotPermitted`, guarde o Request ID e consulte o suporte AWS. A criação manual de um ALB não comprova que a chamada do EKS será aceita.

```bash
hub -n argocd describe application argo-workflows-ui
hub -n argo-workflows describe ingress argo-workflows-ui
```

## Limpar o exercício

Siga a [remoção da interface pública](../../workflow-plane/argo-workflows/teardown.md#1-remover-o-endpoint-público-e-conferir-consumidores) mesmo após uma falha parcial. O certificado pode ser reutilizado nas próximas montagens.
