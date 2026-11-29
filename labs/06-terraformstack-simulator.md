# Etapa 06 — TerraformStack Simulator

[← Etapa 05](05-terraformstack-runtime.md) · [Etapa 07 →](07-crossplane-core.md)

## Objetivo

Executar Terraform no Hub e comprovar a criação de um ConfigMap pelo Simulator.

## O que será feito

Aplicar os CRs de teste, acompanhar o Workflow e conferir o conteúdo gerado.

## Por que fizemos assim

A infraestrutura exclusiva do exercício (PVCs de 5 GiB, StorageClass, namespace e RBAC) entra nesta etapa. O Simulator usa o mesmo contrato de execução do TerraformStack com um recurso Kubernetes de teste. O runner consulta o OPA e mantém o state do ensaio no PVC.

## 1. Executar e conferir

```bash
source labs/hub.sh
hub_connect
hub apply -k control-plane/terraformstack/examples/simulator/runtime
hub apply -k control-plane/terraformstack/examples/simulator
hub -n platform-system wait terraformstack/simulator-network --for=condition=Ready --timeout=8m
hub -n argo-workflows get workflows,pvc
hub -n terraformstack-simulator get configmap simulator-network -o 'jsonpath={.data.network\.json}{"\n"}'
```

## O que observar

O primeiro Workflow chega a `Succeeded`, o TerraformStack informa `Verified` e o ConfigMap contém o JSON de rede do ensaio. `simulator-dependent` chega suspenso no manifesto.

## 2. Exercitar as decisões OPA pelo GitOps

Nas validações de governança, sincronizar uma revisão de teste e conferir os resultados `AutoApply`, `RequireApproval` e `Deny`. Na aprovação, conferir o hash do plano, a identidade autorizada e o claim antes do apply. [Fluxo do TerraformStack](../docs/flows/terraformstack.md)

## 3. Observar drift e reconciliação

Alterar um campo do ConfigMap de teste e conferir o retorno ao valor da revisão fixada depois da próxima tentativa. Usar o status e os Events para correlacionar o resultado com o Workflow.

## 4. Exercitar destroy e limpar

Em um ensaio de teardown, autorizar o plano de destroy do ConfigMap de teste, conferir o resultado e remover os recursos exclusivos do exercício. [Contrato de execução](../docs/flows/terraformstack-execution-contract.md)

## Evidências de aceite

### Primeiro apply no Hub EKS

Em 28/11/2026, aplicamos os CRs de teste pela API. O runner foi baixado do ECR privado por digest e o PVC de `simulator-network` ficou `Bound` com a StorageClass do EKS Auto Mode. O Workflow concluiu em `Succeeded`, o TerraformStack informou `Verified` e o ConfigMap de teste foi criado.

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

[← Etapa 05](05-terraformstack-runtime.md) · [Roteiro](../docs/learning-roadmap.md) · [Etapa 07 →](07-crossplane-core.md)
