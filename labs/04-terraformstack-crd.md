# Etapa 04 — API do TerraformStack

[← Etapa 03](03-argo-workflows.md) · [Etapa 05 →](05-terraformstack-runtime.md)

## Objetivo

Publicar a API do TerraformStack no Hub pelo Argo CD e validar seu contrato declarativo sem executar Terraform.

## O que será feito

Registrar a Application no projeto `control-plane`, sincronizar o CRD canônico, conferir a API discovery e testar aceitação, rejeição e defaults usando dry-run no servidor.

## Por que fizemos assim

O [CRD](../control-plane/terraformstack/crd/terraformstack.yaml) estende a API Kubernetes com o tipo `platform.example.io/v1alpha1`, `kind: TerraformStack`. O CRD é cluster-scoped, mas cada instância é namespaced. O schema OpenAPI define campos, tipos e defaults; CEL restringe os caminhos da fonte. O subrecurso `/status` permite ao controller publicar o resultado sem alterar a intenção declarada em `spec`.

Instalar o CRD não instala o controller nem executa Terraform. O controller Go e a integração com Argo Workflows entram na Etapa 05; a execução real do Simulator, na Etapa 06. [Contrato](../docs/flows/terraformstack.md) · [Execution Contract](../docs/flows/terraformstack-execution-contract.md).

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
kubectl --context "${hub_arn:?}" -n argocd get appproject control-plane
sed -e "s|HUB_EKS_ARN|${hub_arn:?}|g" -e "s|targetRevision: main$|targetRevision: ${revision:?}|g" \
  workflow-plane/argocd/hub/catalog/terraformstack/terraformstack-crd.yaml | kubectl --context "${hub_arn:?}" apply -f -
kubectl --context "${hub_arn:?}" -n argocd wait --for="jsonpath={.status.sync.revision}=$revision" \
  application/terraformstack-crd --timeout=10m
kubectl --context "${hub_arn:?}" -n argocd wait --for="jsonpath={.status.sync.status}=Synced" \
  application/terraformstack-crd --timeout=10m
kubectl --context "${hub_arn:?}" -n argocd wait --for="jsonpath={.status.health.status}=Healthy" \
  application/terraformstack-crd --timeout=10m
```

Abrir `terraformstack-crd` no Argo CD, conferir o projeto, destino por ARN, revisão Git e diff. A [Application](../workflow-plane/argocd/hub/catalog/terraformstack/terraformstack-crd.yaml) aponta exclusivamente para o diretório do CRD, sem Helm. A sincronização ocorre automaticamente ao registrar a Application.

O CRD tem as anotações `Prune=false,Delete=false` em `argocd.argoproj.io/sync-options`. A Application não tem finalizer de cascata. Essas proteções preservam a API quando o manifesto deixa de ser desejado ou a Application é removida pelo Argo CD. Não protegem contra uma exclusão explícita por um operador Kubernetes.

## 2. Conferir a API

<!-- make:up -->
```bash
kubectl --context "${hub_arn:?}" -n argocd get application terraformstack-crd
kubectl --context "${hub_arn:?}" wait --for=condition=Established crd/terraformstacks.platform.example.io --timeout=120s
kubectl --context "${hub_arn:?}" api-resources --api-group=platform.example.io
kubectl --context "${hub_arn:?}" explain terraformstack.spec --api-version=platform.example.io/v1alpha1
```

A Application deve ficar `Synced` e `Healthy`. Conferir o tipo namespaced e a versão `v1alpha1`. Se a sincronização falhar, revisar `kubectl --context "${hub_arn:?}" -n argocd describe application terraformstack-crd` e a operação na UI. Não aplicar o CRD em paralelo por outro reconciliador.

## 3. Validar exemplos e defaults

Os [exemplos do Simulator](../control-plane/terraformstack/examples/simulator/stacks.yaml) permanecem canônicos para a Etapa 06. Os [fixtures de validação](../control-plane/terraformstack/examples/validation/valid.yaml) são exclusivos para dry-run; nunca sincronizar esse diretório pelo Argo CD.

```bash
kubectl --context "${hub_arn:?}" apply --dry-run=server -k control-plane/terraformstack/examples/simulator
kubectl --context "${hub_arn:?}" create --dry-run=server -f control-plane/terraformstack/examples/validation/valid.yaml -o yaml
```

O servidor deve aceitar os exemplos e retornar `spec.sourceRef.version: latest`, `spec.suspend: false`, `spec.lifecycle.destroy: false` e `spec.lifecycle.destroyResourcesOnDeletion: false`. O fixture inclui `lifecycle: {}` para exercitar os defaults do objeto aninhado. A resolução da revisão Git e a autorização de apply/destroy são responsabilidades do runtime, não do schema.

## 4. Validar rejeições

Executar os comandos separadamente. Ambos devem falhar com erro de validação do campo indicado, não com erro de autenticação, conectividade ou discovery.

```bash
kubectl --context "${hub_arn:?}" create --dry-run=server -f control-plane/terraformstack/examples/validation/invalid-source.yaml
```

Esperado: ausência de `spec.sourceRef.path`.

```bash
kubectl --context "${hub_arn:?}" create --dry-run=server -f control-plane/terraformstack/examples/validation/invalid-path.yaml
```

Esperado: rejeição do segmento `..` pela regra CEL.

## O que observar

- Application sincronizada e API estabelecida.
- Exemplos válidos aceitos; defaults materializados pelo servidor.
- Exemplos inválidos rejeitados pelos motivos esperados.
- Nenhuma TerraformStack de validação persistida e nenhuma execução Terraform disparada.

```bash
kubectl --context "${hub_arn:?}" get terraformstacks -A
```

Em um Hub limpo nesta etapa, a listagem não contém instâncias. O dry-run não cria recursos persistentes. Não excluir stacks existentes para obter esse resultado.

## Limpar o exercício

Não há fixtures persistidos a remover. Preservar a Application e o CRD para os Labs 05–06. Para desmontar a API, seguir o [teardown do TerraformStack](../control-plane/terraformstack/teardown.md#etapa-04--remover-a-api) somente após resolver os consumidores e o runtime.

## Evidências

O CRD e os exemplos foram validados anteriormente na API do EKS. O sync pelo Argo CD com a nova autorização, os testes negativos e defaults e o teardown explícito ainda precisam de aceite no Hub limpo.
