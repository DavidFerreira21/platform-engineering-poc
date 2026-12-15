# Exercício manual — IaC Stack Simulator

[← Etapa 04](../04-iacstack-runtime.md) · [Spoke Foundation →](../13-uat-spoke-foundation.md)

Este exercício é opcional. A montagem padrão da POC não depende dele.

## Objetivo

Validar o IaCStack de ponta a ponta, usando Terraform real para reconciliar ConfigMaps no Hub, sem provisionar infraestrutura AWS de workload.

## O que será feito

Sincronizar os recursos auxiliares e as solicitações em Applications separadas; validar execução, decisões OPA, dependências, drift, state e destroy.

## Por que fizemos assim

O runtime da Etapa 04 é independente das solicitações. O Simulator usa o bucket central da plataforma, com uma chave de state por stack, locking S3 e artifacts nativos do Argo Workflows. Cada Pod usa workspace efêmero e a Pod Identity do executor. O Argo CD fixa a revisão Git na anotação da intenção. O controller resolve o lifecycle da solicitação; a pipeline executa Terraform e OPA. O acesso humano usa a identidade administrativa do Hub, sem perfil dedicado de aprovador. O gate, o hash e o claim continuam obrigatórios quando previstos pela política.

## 1. Preparar e sincronizar o Simulator

Na raiz do monorepo, com as Applications da Etapa 04 sincronizadas:

```bash
bash labs/preflight.sh --before simulator
region="${HUB_REGION:-us-east-1}"
hub_arn="$(aws --profile platform-hub --region "$region" --no-cli-pager eks describe-cluster \
  --name platform-hub --query cluster.arn --output text)"
kubectl --context "${hub_arn:?}" get --raw=/readyz
revision="$(git rev-parse HEAD)"
sed -e "s|HUB_EKS_ARN|${hub_arn:?}|g" -e "s|targetRevision: main$|targetRevision: ${revision:?}|g" \
  workflow-plane/argocd/hub/catalog/iacstack/iacstack-simulator-runtime.yaml | kubectl --context "${hub_arn:?}" apply -f -
kubectl --context "${hub_arn:?}" -n argocd wait --for="jsonpath={.status.sync.revision}=$revision" \
  application/iacstack-simulator-runtime --timeout=10m
kubectl --context "${hub_arn:?}" -n argocd wait --for="jsonpath={.status.sync.status}=Synced" \
  application/iacstack-simulator-runtime --timeout=10m
kubectl --context "${hub_arn:?}" -n argocd wait --for="jsonpath={.status.health.status}=Healthy" \
  application/iacstack-simulator-runtime --timeout=10m
```

O auto-sync instala iacstack-simulator-runtime no projeto workflow-plane. Conferir o namespace, RBAC e Admission Policy:

```bash
kubectl --context "${hub_arn:?}" get namespace terraformstack-simulator
kubectl --context "${hub_arn:?}" get validatingadmissionpolicy iacstack-simulator-configmaps
```

Não criar PVCs ou volumes EBS para este exercício.

```bash
sed -e "s|HUB_EKS_ARN|${hub_arn:?}|g" -e "s|targetRevision: main$|targetRevision: ${revision:?}|g" \
  workflow-plane/argocd/hub/catalog/iacstack/iacstack-simulator.yaml | kubectl --context "${hub_arn:?}" apply -f -
kubectl --context "${hub_arn:?}" -n argocd wait --for="jsonpath={.status.sync.revision}=$revision" \
  application/iacstack-simulator --timeout=15m
kubectl --context "${hub_arn:?}" -n argocd wait --for="jsonpath={.status.sync.status}=Synced" \
  application/iacstack-simulator --timeout=15m
```

O registro dispara auto-sync do Simulator no projeto control-plane. A revisão inicial é fixada no SHA publicado; não habilitar prune automático. A instalação espera apenas o sync dos CRs, não o resultado do Terraform, que é verificado no exercício seguinte.

## 2. Primeiro apply e NoChanges

```bash
kubectl --context "${hub_arn:?}" -n platform-system wait iacstack/simulator-network --for=condition=Ready --timeout=8m
kubectl --context "${hub_arn:?}" -n platform-system get iacstack simulator-network -o yaml
kubectl --context "${hub_arn:?}" -n argo-workflows get workflows
kubectl --context "${hub_arn:?}" -n terraformstack-simulator get configmap simulator-network -o 'jsonpath={.data.network\.json}{"\n"}'
```

Esperado: baseline 10.81.0.0/16, Workflow Succeeded e resultado Verified. A stack dependente permanece suspensa. Conferir a chave do state e o marcador de binding, sem ler seu conteúdo, e os artifacts do Workflow:

```bash
stack_bucket="$(terraform -chdir=foundation/stacks/platform-hub output -raw terraformstack_bucket)"
aws --profile platform-hub --region "$region" --no-cli-pager s3api list-objects-v2 --bucket "$stack_bucket" --prefix backend/simulator/network/ --query 'Contents[].Key'
aws --profile platform-hub --region "$region" --no-cli-pager s3api list-objects-v2 --bucket "$stack_bucket" --prefix artifacts/ --query 'Contents[].Key'
kubectl --context "${hub_arn:?}" -n argo-workflows get pvc
```

A chave network/terraform.tfstate e .binding devem existir; nenhum PVC do Simulator é necessário. O lockfile pode ser transitório. Conferir o acesso aos artifacts na UI sem divulgar planos.

Aguardar a próxima checagem de drift (45s, além do tempo de execução). Confirmar um novo Workflow com resultado NoChanges e step cleanup Succeeded; a limpeza do workspace é efêmera e os artifacts expiram pelo lifecycle S3. A revisão em status.resolvedSource.reference deve corresponder à revisão resolvida no Git. Não confundir um Ready anterior com resultado de nova tentativa: acompanhar nome do Workflow, observedGeneration, revisão e fase.

## 3. Exercitar as decisões OPA pelo GitOps

Usar a UI do Argo Workflows conforme a [guia de acesso ao Argo Workflows](argo-workflows.md#3-acessar-a-interface-web). Para o teste de mudanças, criar uma branch exclusiva do laboratório a partir de main atualizado e publicar revisões, sem merge na main. O Simulator lê a configuração fictícia de UAT do monorepo; nunca sincronizar essas revisões em Applications ou stacks AWS.

```bash
git switch -c lab06/simulator
sed -i 's/10.81.0.0\/16/10.82.0.0\/16/' foundation/config/entity-a/uat/network.yaml
git add foundation/config/entity-a/uat/network.yaml
git commit -m 'Simulator: mudança declarada para aprovação'
git push -u origin lab06/simulator
revision="$(git rev-parse HEAD)"
kubectl --context "${hub_arn:?}" -n argocd patch application iacstack-simulator --type merge -p "{\"spec\":{\"source\":{\"targetRevision\":\"$revision\"}}}"
```

A alteração de targetRevision dispara auto-sync. Conferir a anotação de revisão e acompanhar a nova tentativa:

```bash
kubectl --context "${hub_arn:?}" -n platform-system get iacstack simulator-network -o yaml
kubectl --context "${hub_arn:?}" -n argo-workflows get workflows
```

Esperado: RequireApproval e gate approval suspenso. O gate tem duração máxima de 24 horas; sem aprovação válida, a autorização deve ser rejeitada e um novo plan será necessário. Validar também a expiração do gate em um ensaio com duração reduzida e restaurar o valor de 24h antes do aceite. Na UI, revisar o plano nativo nos **Logs** do nó `plan` ou abrir o artifact `plan-review`. No nó `approval`, selecionar **Resume**, escolher `Approve` e confirmar. A pipeline vincula a decisão ao plano dessa execução. Após a decisão, o plano continua disponível no nó `plan`. Não alterar diretamente o status do IaCStack nem contornar o claim. Confirmar Verified e CIDR 10.82.0.0/16. O resultado da aprovação deve corresponder ao Workflow e à revisão observados.

Para Deny, publicar outra revisão na mesma branch:

```bash
sed -i 's/10.82.0.0\/16/0.0.0.0\/0/' foundation/config/entity-a/uat/network.yaml
git commit -am 'Simulator: CIDR fora da política'
git push
revision="$(git rev-parse HEAD)"
kubectl --context "${hub_arn:?}" -n argocd patch application iacstack-simulator --type merge -p "{\"spec\":{\"source\":{\"targetRevision\":\"$revision\"}}}"
```

Aguardar auto-sync e conferir o bloqueio, sem apply e com ConfigMap ainda em 10.82.0.0/16. Restaurar 10.81.0.0/16 na branch, publicar nova revisão, atualizar targetRevision como acima e sincronizar. A volta declarada ao baseline pode exigir aprovação; concluir o gate quando solicitado. Confirmar Verified antes de testar drift.

## 4. Observar drift

```bash
current="$(kubectl --context "${hub_arn:?}" -n terraformstack-simulator get configmap simulator-network -o jsonpath='{.data.network\.json}')"
drifted="$(printf '%s' "$current" | jq -c '.vpc.cidr="10.83.0.0/16"')"
patch="$(jq -nc --arg value "$drifted" '{data:{"network.json":$value}}')"
kubectl --context "${hub_arn:?}" -n terraformstack-simulator patch configmap simulator-network --type merge -p "$patch"
```

Aguardar a próxima reconciliação e confirmar AutoApply e retorno a 10.81.0.0/16 sem novo sync do Argo CD. Correlacionar o status da stack, Events e logs do Workflow. Usar jq no terminal para ler JSON, sem imprimir state, tokens ou arquivos de plano.

### Ensaio para o vídeo

A [Etapa 01](../01-platform-management-cluster.md#4-configurar-o-argo-cd-central) instala o check da capability gerenciada. No Argo **CD**, abra a Application **iacstack-simulator** e selecione o recurso **IaCStack/simulator-network**. Use o indicador de saúde **desse recurso**: a dependente suspensa pode alterar a saúde agregada da Application.

Para não depender de capturar um alerta que some rápido, use o caso de aprovação que já existe no Simulator, sem alterar a política:

1. Siga a seção 3 até aprovar e aplicar o CIDR declarado **10.82.0.0/16**. Pare antes da demonstração de Deny e da volta ao baseline. Mostre a stack pronta e a Application **Synced**.
2. Repita a alteração externa desta seção para **10.83.0.0/16** no ConfigMap, sem mudar o Git nem a IaCStack. A correção desejada é para **10.82.0.0/16**. A [política do Simulator](../../workflow-plane/policy-engine/modules/simulator/policy.rego) só dá auto-apply para o baseline nestas correções; para 10.82, espere **RequireApproval**.
3. Antes de aprovar, confirme no terminal:

   ```bash
   kubectl --context "${hub_arn:?}" -n platform-system get iacstack simulator-network      -o jsonpath='{.status.driftPending}{"
"}'
   ```

   Espere `true` e observe **Degraded** na stack, com a mensagem de drift, enquanto o sync continua **Synced**. Não altere o status manualmente.
4. No Argo **Workflows**, abra a execução atual, revise o plano e aprove a correção. Volte ao Argo **CD** e confira a saúde da stack voltar a **Healthy** após `Ready`, sem novo sync. O ConfigMap deve voltar a **10.82.0.0/16**. Para seguir os outros exercícios, restaure o baseline como no fim da seção 3.

A previsão acima depende da próxima checagem de 45s mais o tempo da pipeline e da atualização da UI. Sem drift pendente, **Synced** não atesta a saúde da AWS; atesta a sincronização do manifesto. A gravação é manual e não faz parte do `make up`.

## 5. Validar dependências e state

Na branch de ensaio, editar somente simulator-dependent em control-plane/iacstack/examples/simulator/stacks.yaml: definir suspend: false, manter dependsOn: simulator-network. Publicar o commit, atualizar targetRevision pelo SHA como na seção 3 e sincronizar. Confirmar Ready e Verified da dependente, state S3 e ConfigMap próprios.

```bash
kubectl --context "${hub_arn:?}" -n platform-system get iacstacks
aws --profile platform-hub --region "$region" --no-cli-pager s3api list-objects-v2 --bucket "$stack_bucket" --prefix backend/simulator/ --query 'Contents[].Key'
kubectl --context "${hub_arn:?}" -n terraformstack-simulator get configmaps
kubectl --context "${hub_arn:?}" -n argo-workflows get workflows
kubectl --context "${hub_arn:?}" -n platform-system get events --sort-by=.metadata.creationTimestamp
```

As stacks devem apontar para chaves distintas no mesmo bucket. Conferir os logs dos steps e cleanup Succeeded pela UI. Não remover os objetos de state ou binding. Os testes avançados de concorrência, integridade, retry, troca de líder, retenção e OpenTofu constam nas evidências abaixo e precisam ser repetidos para o novo aceite.

## 6. Validar locking e identidade

Durante a execução de plan/apply, observar a criação e remoção transitória da chave terraform.tfstate.tflock no bucket, usando list-objects-v2 no prefixo da stack. Confirmar a identidade de origem pelos eventos AWS disponíveis e a existência da associação Pod Identity. Para concorrência, usar uma chave de state descartável e separada das stacks do exercício; não criar um lock manual nem forçar unlock de uma execução real. Repetir o teste de recusa de plan concorrente no backend S3 antes de aceitar o locking. A identidade e a assunção de role cross-account são conferidas antes do plan da [Spoke Foundation](../13-uat-spoke-foundation.md).

## 7. Exercitar destroy e limpar

Seguir o [teardown do Simulator](../../control-plane/iacstack/teardown.md#exercício-opcional--remover-o-simulator). Publicar intenção de destroy explícita na branch de ensaio, primeiro da dependente e depois da Network, sincronizar e aprovar os respectivos planos. Só depois da confirmação de Destroyed/Verified e ausência dos ConfigMaps remover solicitações, Applications e recursos auxiliares. Não excluir state para substituir destroy.

## O que observar

O apply confere o manifesto de integridade do workspace (fonte, variáveis, lockfile, plano, contexto e binding) contra o hash publicado pelo plan, antes do init. Os artifacts permanecem no S3 por sete dias. Validar no EKS o acesso pelos containers main, init e wait do Argo, incluindo o download e upload dos artifacts via Pod Identity.

| Cenário | Resultado esperado |
| --- | --- |
| Primeiro apply | Verified |
| Checagem periódica | NoChanges |
| OPA RequireApproval | Decisão explícita no gate vinculado ao plano da execução |
| OPA Deny | Sem apply |
| Drift | AutoApply e baseline restaurado |
| Dependências | Ordem respeitada e state isolado |
| Destroy | Destroyed/Verified antes de excluir state |
| Limpeza | Sem recursos Kubernetes exclusivos residuais; state e artifacts preservados conforme lifecycle |

O novo procedimento GitOps e o backend S3, locking e artifacts ainda precisam de aceite no EKS.

## Evidências de aceite

### Primeiro apply no Hub EKS

Em 28/11/2026, aplicamos os CRs de teste pela API. O runner foi baixado por digest na instalação anterior e o PVC de `simulator-network` ficou `Bound` com a StorageClass do EKS Auto Mode. O Workflow concluiu em `Succeeded`, o IaCStack informou `Verified` e o ConfigMap de teste foi criado.

### Uso do PVC em checagens periódicas

A sequência de checagens periódicas mostrou que checkouts e arquivos de plano acumulados no PVC podiam esgotar seus 1 GiB. A pipeline passou a limpar o diretório da tentativa ao concluir os passos. O state e o marcador de binding ficam na raiz do PVC. Em volumes criados antes dessa mudança, identificar Workflows terminais antes de remover seletivamente seus diretórios. Preservar os arquivos das falhas enquanto o diagnóstico estiver em andamento.

Após remover somente os diretórios das tentativas bem-sucedidas do teste, a ocupação do PVC caiu para 3%. Repetimos a reconciliação com a mesma revisão Git. O Workflow retornou `NoChanges` e o step `cleanup` ficou `Succeeded`. Em seguida, alteramos o CIDR fictício do ConfigMap para simular drift. O OPA retornou `AutoApply` e o Simulator restaurou o valor de referência.

### Validação automatizada do runtime consolidado

Os PRs #60–#62 acrescentaram logging, seleção de integrações, autorização opcional e observabilidade por CR. A CI do [PR #62](https://github.com/DavidFerreira21/platform-engineering-poc/pull/62) passou nas validações do controller e do runner. Os cenários de múltiplos aliases e `authorization: false` têm cobertura automatizada. A integração de referência mantém o handshake habilitado. As subseções dos ensaios iniciais abaixo identificam as revisões e os resultados de cada execução.

### Aceite do contrato na revisão do PR #58

O ensaio inicial usou as revisões da refatoração. Depois do merge, repetimos o procedimento daquela revisão com a `main` em `ce89b5f`. Os cenários versionaram somente dados do Simulator e as mudanças aplicadas foram ConfigMaps locais. [PR #58](https://github.com/DavidFerreira21/platform-engineering-poc/pull/58).

| Cenário | Resultado observado |
| --- | --- |
| GitOps e drift | O primeiro apply criou o baseline. O plan periódico retornou `NoChanges` sem claim. A alteração externa para `10.83.0.0/16` foi detectada e corrigida no commit já fixado. |
| Política e UI | O Resume autorizado aplicou `10.82.0.0/16` e apareceu na auditoria. Rejeição, hash incorreto, negativa do OPA e erro de Rego preservaram esse valor. A identidade somente leitura não tinha permissão de atualizar Workflows. |
| Outputs e integridade | Outputs ausentes, inválidos e contraditórios terminaram em `InvalidExecutionContract`. A adulteração do binário falhou antes do claim. O retry usou a mesma referência e o mesmo vínculo e exigiu outra aprovação. |
| Idempotência e cancelamento | O sync repetido e a troca de líder conservaram o gate. Um novo commit terminou a espera obsoleta antes de criar o próximo Workflow. Uma revisão que chegou após o claim aguardou o apply e a verificação anteriores. A admissão recusou claim sem autorização. |
| Origem e destino | O Workflow recusou repositório e contexto fora do perfil antes de preparar o volume. Uma mudança de vínculo foi recusada com `BindingChanged` e o ConfigMap foi preservado. |
| Dependências e destroy explícito | O controller detectou o ciclo, aguardou a Network ficar pronta e provisionou a dependente com state próprio. O destroy da Network só alcançou o gate depois do destroy verificado da dependente. A rejeição preservou o ConfigMap. A aprovação subsequente removeu o ConfigMap e manteve o CR em `Destroyed`. |
| Retain, vínculo do PVC e finalizer | A exclusão padrão preservou o ConfigMap e o PVC. Recriar o CR com um perfil incompatível retornou `StateBindingMismatch`. Restaurar o perfil retomou o state com `NoChanges`. O destroy opt-in na exclusão removeu o ConfigMap e liberou o finalizer após aprovação e verificação. |
| OpenTofu 1.13.9 | Com PVC novo, o Simulator passou por plan JSON, OPA, apply automático, atualização de CIDR aprovada, revalidação, verify e destroy aprovado. O backend local recusou um plan concorrente durante apply em testes separados com Terraform e OpenTofu. |

### Revisão anterior

Em 26/11/2026, recriamos o cluster do ensaio inicial e seguimos o procedimento daquela revisão. O WorkflowTemplate foi sincronizado a partir de `e7245bd`. Para os testes de dependência e teardown, reconstruímos o controller com a correção `77e4b77`. O Kubernetes registrou o ImageID `sha256:17fb6897534d9569ab8333c09581468eed856306eca44dc860a9fa1a5ec5d6af` no controller e `sha256:8e9155c8134166b516c7d27bc2eab74c40aec79f961a19fb06d185f57eb46a67` no runner.

| Cenário | Resultado observado |
| --- | --- |
| GitOps e OPA | `AutoApply` criou o ConfigMap com `10.81.0.0/16`. O Resume autorizado aplicou `10.82.0.0/16` e registrou o aprovador na auditoria. Token somente leitura, rejeição, hash incorreto, `Deny` e `PolicyError` preservaram o valor já aplicado. |
| Integridade, retry e drift | Plano adulterado e deadline do Pod de plan dispararam novas tentativas. Após a volta ao baseline, a checagem periódica detectou `10.83.0.0/16` e restaurou o CIDR na mesma revisão. |
| Concorrência | Sync repetido e troca de líder conservaram o gate. Uma revisão nova cancelou um gate obsoleto. Quando o apply já tinha iniciado, a nova revisão aguardou a conclusão do verify anterior. |
| Dependência e teardown | A dependente chegou a `Ready` com ConfigMap e state próprios. O destroy da Network foi bloqueado até a dependente ser destruída. O destroy explícito aprovado removeu o ConfigMap e manteve o CR. |
| Exclusão | A exclusão padrão preservou ConfigMap e PVC. O sync seguinte retomou o state com `NoChanges`. A exclusão opt-in removeu ConfigMap e CR após aprovação e verificação. O Hub permaneceu disponível após a limpeza. |

[← Etapa 04](../04-iacstack-runtime.md) · [Roteiro](../../docs/learning-roadmap.md) · [Spoke Foundation →](../13-uat-spoke-foundation.md)
