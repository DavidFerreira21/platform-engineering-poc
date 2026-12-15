# IaC Stack — diagnóstico, atualização e evidências

[Voltar à instalação](../04-iacstack-runtime.md)

## Por que fizemos assim

Os controllers de `platform-system` e `contoso-bank-uat` pertencem ao Control Plane; o WorkflowTemplate, runner e políticas ao Workflow Plane. Cada Application tem lifecycle próprio. As Applications dos controllers fixam o chart OCI `0.1.0` e usa a imagem pública da [release oficial](https://github.com/iacstack/iac-stack-controller/releases/tag/v0.1.0). O GitHub Actions publica o runner da POC no GHCR. O WorkflowTemplate usa a imagem por digest. A ServiceAccount do runner usa Pod Identity com a TerraformClient da Plataforma para state e artifacts. A pipeline assume a TerraformExecution local ou passa pela Client da conta de destino. O RBAC de claim é declarado separadamente em `platform-system` e `contoso-bank-uat`, junto com as políticas de admissão no overlay da POC. Os recursos específicos do Simulator são preparados no exercício do Simulator. A integração de referência ainda contém seu perfil e políticas. O operador usa a identidade administrativa existente para aprovar; OPA, hash do plano, claim e controles das identidades técnicas continuam ativos.

## Atualizar um Hub com a alpha.2 instalada

Antes de iniciar a demo, com o Hub descartável sem IaCStacks nem execuções ativas, atualize o checkout da `main` para a revisão publicada e execute `make up-03` seguido de `make up-04`. O Argo CD preserva o CRD de stacks, instala o CRD de aprovação e substitui a imagem do controller no lugar. Não desinstale a alpha, não use Helm direto no runtime gerenciado pelo Argo CD e não remova o state. Para um Hub com stacks ou workflows ativos, siga o [guia de upgrade](https://iacstack.io/docs/operations/troubleshooting/#upgrade-from-alpha2-to-v010) e não use este roteiro de Hub vazio.

## Migrar um Hub que ainda usa o controller antigo

Não troque o Deployment enquanto houver workflows ativos, inclusive gates de aprovação. Drene as execuções e coordene uma janela de manutenção. Preserve os CRs, o CRD, o state e o bucket de artifacts.

O chart usa um selector de Deployment diferente, que o Kubernetes não deixa alterar em um objeto existente. Em um **Hub descartável sem IaCStacks nem execuções ativas**, desabilite o auto-sync da Application legada, confira que ela não tem finalizer de cascata e remova apenas essa Application sem cascata e o Deployment antigo. Então rode as etapas 03 e 04. Não apague o CRD, o namespace nem o state para trocar o controller. Em um Hub com stacks existentes, o make bloqueia por segurança: planeje migração e rollback antes de trocar a Application.

## Abrir relatórios do workflow no Argo

A Foundation associa a ServiceAccount `argo-workflows-server` a uma role
separada. Ela só lê `plan-review.txt`, `plan-review.html` e
`policy-review.html` sob o prefixo de artifacts. O runner continua com sua
identidade própria. A UI não ganha permissão para ler state, workspace,
entrada bruta de política ou para gravar no S3.

Em um Hub já instalado, confira a conta e rode `make up-01` com a revisão
publicada. Revise o plano: para acrescentar apenas esse acesso, não espere
substituições ou destruição. Depois da associação, reinicie **só** o Argo
Server, para os Pods receberem a identidade na criação; o rollout do servidor
não reinicia os pods dos Workflows. Abra um novo port-forward se o anterior
tiver fechado. No contexto do Hub:

```bash
kubectl -n argo-workflows rollout restart deployment/argo-workflows-server
kubectl -n argo-workflows rollout status deployment/argo-workflows-server --timeout=180s
```

Abra um relatório já existente e confirme que funciona; não é necessário
reexecutar o apply só para testar a leitura. O workspace bruto permanece
inacessível pela UI. Se o relatório não abrir, compare o `head-object` com a
identidade do operador e o log do Deployment do Argo Server.

## Acompanhar um apply

No Argo Workflows, abra os logs do step `apply`. O runner mostra início, espera e conclusão de operações, com duração e contagens quando disponíveis; não publica nomes, IDs, valores de recursos ou mensagens do provedor. O log completo permanece no workspace restrito para investigação autorizada. O progresso não substitui o resultado de verificação: confirme o status final no IaCStack antes de repetir uma tentativa.

## Limpar o exercício

Não há solicitação criada nesta etapa. Para desmontar o runtime, seguir o [teardown](../../control-plane/iacstack/teardown.md) antes da remoção da API. Preservar o backend para o próximo ciclo.

## Evidências

O runtime anterior foi exercitado no EKS. A instalação do chart OCI, o sync das proteções locais e a execução do Simulator com as imagens desta release precisam de aceite no Hub. A validação em Kind não substitui a verificação de Pod Identity, S3 e Argo CD no EKS.
