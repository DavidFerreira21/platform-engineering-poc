# Etapa 04 — API do IaCStack

[← Etapa 03](03-argo-workflows.md) · [Etapa 05 →](05-iacstack-runtime.md)

## Objetivo

Publicar a API do IaCStack no Hub pelo Argo CD e validar seu contrato declarativo sem executar Terraform.

## O que será feito

Registrar a Application no projeto `control-plane`, sincronizar o CRD canônico, conferir a API discovery e testar aceitação, rejeição e defaults usando dry-run no servidor.

## Por que fizemos assim

O [CRD da release](https://github.com/iacstack/iac-stack-controller/blob/v0.1.0/config/crd/iacstack.yaml) estende a API Kubernetes com o tipo `iacstack.io/v1alpha1`, `kind: IaCStack`. O CRD é cluster-scoped, mas cada instância é namespaced. O schema OpenAPI define campos, tipos e defaults; CEL restringe os caminhos da fonte. O subrecurso `/status` permite ao controller publicar o resultado sem alterar a intenção declarada em `spec`.

Esta etapa usa um Hub limpo. `spec.inputs` encaminha os parâmetros declarados ao workflow. `spec.lifecycle.deletionPolicy` usa `Retain` por padrão e aceita `Destroy` para solicitar teardown governado na exclusão do CR.

Instalar o CRD não instala o controller nem executa Terraform. O controller Go e a integração com Argo Workflows entram na Etapa 05; a execução real do Simulator, na Etapa 06. [Contrato](../docs/flows/iacstack.md) · [Execution Contract](../docs/flows/iacstack-execution-contract.md).

## 1. Conectar e registrar a Application

Na raiz do monorepo, com a sessão SSO do Hub ativa e as etapas anteriores concluídas:

<!-- make:up -->
```bash
bash labs/preflight.sh --before 04
region="${HUB_REGION:-us-east-1}"
hub_arn="$(aws --profile platform-hub --region "$region" --no-cli-pager eks describe-cluster \
  --name platform-hub --query cluster.arn --output text)"
kubectl --context "${hub_arn:?}" get --raw=/readyz
revision="$(git rev-parse HEAD)"
stack_crd_uid="$(kubectl --context "${hub_arn:?}" get crd iacstacks.iacstack.io --ignore-not-found -o jsonpath='{.metadata.uid}')"
kubectl --context "${hub_arn:?}" -n argocd get appproject control-plane
source labs/hub.sh
source labs/iacstack-release-mode.sh
rc_validate
if [[ "${ECR:-0}" == 1 ]]; then
  bash labs/install-iacstack-ecr.sh crds
else
  rc_assert_official
sed -e "s|HUB_EKS_ARN|${hub_arn:?}|g" -e "s|targetRevision: main$|targetRevision: ${revision:?}|g" \
  workflow-plane/argocd/hub/catalog/iacstack/iacstack-crd.yaml | kubectl --context "${hub_arn:?}" apply -f -
kubectl --context "${hub_arn:?}" -n argocd wait --for="jsonpath={.status.sync.revision}=$revision" \
  application/iacstack-crd --timeout=10m
kubectl --context "${hub_arn:?}" -n argocd wait --for="jsonpath={.status.sync.status}=Synced" \
  application/iacstack-crd --timeout=10m
kubectl --context "${hub_arn:?}" -n argocd wait --for="jsonpath={.status.health.status}=Healthy" \
  application/iacstack-crd --timeout=10m
fi
```

Abrir `iacstack-crd` no Argo CD, conferir o projeto, destino por ARN, revisão Git e diff. A [Application](../workflow-plane/argocd/hub/catalog/iacstack/iacstack-crd.yaml) aponta para um overlay pequeno que usa os schemas oficiais de stack e aprovação da release `v0.1.0`. O overlay só acrescenta as proteções de remoção do Argo CD. O chart do controller na Etapa 05 pula a instalação de CRDs para manter um único dono da API. A sincronização ocorre automaticamente ao registrar a Application.

Os dois CRDs têm as anotações `Prune=false,Delete=false` em `argocd.argoproj.io/sync-options`. A Application não tem finalizer de cascata. Essas proteções preservam a API quando o manifesto deixa de ser desejado ou a Application é removida pelo Argo CD. Não protegem contra uma exclusão explícita por um operador Kubernetes.

## 2. Conferir a API

<!-- make:up -->
```bash
if [[ "${ECR:-0}" != 1 ]]; then
  kubectl --context "${hub_arn:?}" -n argocd get application iacstack-crd
fi
kubectl --context "${hub_arn:?}" wait --for=condition=Established --timeout=120s \
  crd/iacstacks.iacstack.io crd/iacstackapprovals.iacstack.io
if [[ -n "$stack_crd_uid" ]]; then
  test "$stack_crd_uid" = "$(kubectl --context "${hub_arn:?}" get crd iacstacks.iacstack.io -o jsonpath='{.metadata.uid}')"
fi
kubectl --context "${hub_arn:?}" api-resources --api-group=iacstack.io
kubectl --context "${hub_arn:?}" explain iacstack.spec --api-version=iacstack.io/v1alpha1
```

No modo oficial, a Application deve ficar `Synced` e `Healthy`. No [modo ECR](iacstack-candidate.md), as duas CRDs são extraídas do mesmo chart candidato e instaladas pelo operador, sem segundo reconciliador. Conferir o tipo namespaced e a versão `v1alpha1`. Se a sincronização falhar, revisar `kubectl --context "${hub_arn:?}" -n argocd describe application iacstack-crd` e a operação na UI. Não aplicar o CRD em paralelo por outro reconciliador.

## 3. Validar exemplos e defaults

Os [exemplos do Simulator](../control-plane/iacstack/examples/simulator/stacks.yaml) permanecem canônicos para a Etapa 06. Os [fixtures de validação](../control-plane/iacstack/examples/validation/valid.yaml) são exclusivos para dry-run; nunca sincronizar esse diretório pelo Argo CD.

```bash
kubectl --context "${hub_arn:?}" apply --dry-run=server -k control-plane/iacstack/examples/simulator
kubectl --context "${hub_arn:?}" create --dry-run=server -f control-plane/iacstack/examples/validation/valid.yaml -o yaml
```

O servidor deve aceitar os exemplos e retornar `spec.sourceRef.version: latest`, `spec.suspend: false`, `spec.lifecycle.destroy: false` e `spec.lifecycle.deletionPolicy: Retain`. Os defaults de lifecycle também se aplicam quando o bloco é omitido. A resolução da revisão Git e a autorização de apply/destroy são responsabilidades do runtime, não do schema.

## 4. Validar rejeições

Executar os comandos separadamente. Ambos devem falhar com erro de validação do campo indicado, não com erro de autenticação, conectividade ou discovery.

```bash
kubectl --context "${hub_arn:?}" create --dry-run=server -f control-plane/iacstack/examples/validation/invalid-source.yaml
```

Esperado: ausência de `spec.sourceRef.path`.

```bash
kubectl --context "${hub_arn:?}" create --dry-run=server -f control-plane/iacstack/examples/validation/invalid-path.yaml
```

Esperado: rejeição do segmento `..` pela regra CEL.

## O que observar

- Application sincronizada e API estabelecida.
- Exemplos válidos aceitos; defaults materializados pelo servidor.
- Exemplos inválidos rejeitados pelos motivos esperados.
- Nenhuma IaCStack de validação persistida e nenhuma execução Terraform disparada.

```bash
kubectl --context "${hub_arn:?}" get iacstacks -A
```

Em um Hub limpo nesta etapa, a listagem não contém instâncias. O dry-run não cria recursos persistentes. Não excluir stacks existentes para obter esse resultado.

## Limpar o exercício

Não há fixtures persistidos a remover. Preservar a Application e o CRD para os Labs 05–06. Para desmontar a API, seguir o [teardown do IaCStack](../control-plane/iacstack/teardown.md#etapa-04--remover-a-api) somente após resolver os consumidores e o runtime.

## Evidências

A POC usa o schema oficial fixado pela release. O sync desse overlay, o dry-run dos exemplos e o teardown ainda precisam de aceite em um Hub EKS limpo.
