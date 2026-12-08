# Demo IaC Stack: EC2, OPA e drift na conta do Hub

Este é um caminho alternativo após o runtime da Etapa 05. Não execute a Etapa 06
(Simulator) para esta demo: ela usa ConfigMaps e outra política. Use **um Hub
descartável na conta de plataforma**, não uma conta de produção nem uma spoke.
A criação inicia uma EC2 real (com volume), e Hub, ECR, S3 e eventual NLB têm
custo. Nenhum comando abaixo deve ser executado em uma conta que não seja a
sandbox que você conferiu.

A demo usa sub-rede privada, EC2 sem IP público e security group sem ingresso.
O drift muda **só a descrição** de uma regra de egresso do security group dedicado.
Não abra porta, não troque CIDR e não altere um security group compartilhado.

## 1. Preparar o Hub e o runtime

No WSL, siga os [pré-requisitos](00-prerequisites.md) para ferramentas, configuração
local e SSO. Faça checkout da revisão publicada no Git que o Argo e o runner
conseguem ler. Não inclua credenciais, ARNs de acesso privado, state ou tfvars
locais no commit. Comece com a branch limpa e sincronizada com a origem.

```bash
git switch main
git pull --ff-only
git status --short
git rev-parse HEAD
git rev-parse origin/main
export POC_LAB_BRANCH=main
aws sso login --profile platform-hub
make preflight
make up-01
make up-02
```

Os dois SHAs devem coincidir. Revise o plan da Etapa 01 antes de aplicar.
Use a [Etapa 03](03-argo-workflows.md) em modo local para não criar NLB público.
Não execute `make up`: sobe todas as etapas.

```bash
ARGO_UI_PREVIEW=0 make up-03
make up-04
make up-05
```

A Etapa 04 instala a API (CRD); a Etapa 05 instala o controller e o runtime
com Pod Identity, backend S3 e artifacts. A demo usa a mesma conta do Hub.
A automação assume **TerraformExecution-platform-hub** nessa mesma conta;
você não precisa trocar de role manualmente nem usar um profile de spoke.

## 2. Abrir as duas interfaces

**Argo CD** gerenciado: abra a URL da capability e entre pelo IAM Identity Center.

```bash
region="${HUB_REGION:-us-east-1}"
aws --profile platform-hub --region "$region" --no-cli-pager eks describe-capability \
  --cluster-name platform-hub --capability-name argocd \
  --query 'capability.configuration.argoCd.serverUrl' --output text
```

**Argo Workflows**: prefira o port-forward local.

```bash
hub_arn="$(aws --profile platform-hub --region "$region" --no-cli-pager eks describe-cluster \
  --name platform-hub --query cluster.arn --output text)"
kubectl --context "${hub_arn:?}" -n argo-workflows port-forward \
  --address 127.0.0.1 svc/argo-workflows-server 2746:2746
```

Abra [https://localhost:2746](https://localhost:2746). Em outro terminal, gere
o token temporário conforme a [Etapa 03](03-argo-workflows.md#4-acessar-a-interface-web).
Cole no login da UI com o prefixo `Bearer`. Não grave a autenticação, não inclua
o token em comandos da demo gravada e não o use num endpoint sem verificar sua
identidade. Se optar pelo NLB, o script `bash labs/argo-ui-preview.sh up` imprime
a URL e a Etapa 03 descreve a verificação da impressão SHA-256 antes de enviar o token.

## 3. Preparar a conta e criar a EC2

Escolha a VPC e a sub-rede privada da sandbox e uma AMI oficial Amazon Linux 2023 (x86_64, EBS), disponível
na mesma região e compatível com `t3.micro`. Confirme a conta,
a região e que a sub-rede pertence à VPC; não use a VPC default por conveniência.
Substitua apenas os três IDs abaixo, fora do Git.

```bash
bash labs/iacstack-ec2-demo.sh prepare VPC_ID SUBNET_ID AMI_ID
bash labs/iacstack-ec2-demo.sh up
bash labs/iacstack-ec2-demo.sh status
```

`prepare` registra o destino aprovado e a política de execução da demo; não
cria a instância. `up` entrega a intenção ao Argo CD e inicia a reconciliação.
No manifesto, mostre módulo (`foundation/stacks/iacstack-demo-ec2`), workflow e
inputs; o módulo define o restante das regras de criação. No Argo CD confirme
a Application desta demo na revisão publicada. No Argo Workflows, abra a
execução da stack `platform-system/iacstack-ec2-demo`. Abra o artifact
`plan-review-html` no nó `plan` e o `policy-review` no nó `decision`.
O comando `iacstack report plan` da v0.1.0 gera o HTML oficial com o logo e
o resumo das ações e dos recursos. Use o TXT filtrado `plan-review` para
ver os detalhes das mudanças. Compare o parâmetro de saída `plan-hash`
do nó `plan` com o SHA-256 exibido no `policy-review`. O relatório de
decisão usa o layout OPA Decision do laboratório oficial v0.1.0, com a
decisão e o SHA-256 da política aplicada nesta POC.
Se a interface não conseguir servir os artifacts, baixe no S3 só os arquivos
`plan-review.html` e `policy-review.html` com suas credenciais autorizadas.
Não abra nem compartilhe o `workspace.tgz` para revisar o plano. Confirme:

1. Plano cria só os recursos esperados da demo, sem substituições.
2. OPA retorna `AutoApply` e a execução não para no gate manual.
3. `apply` termina com sucesso; a stack reporta `Ready` para a execução atual
   e a instância aparece na EC2 da conta conferida.

Se houver `Deny`, falta de identidade, caminho de módulo incorreto ou um plano
diferente, não desabilite OPA nem amplie a role para liberar a demo: revise os
logs e os inputs. Antes de provocar drift, espere uma checagem normal sem
mudanças e confirme `NoChanges` na execução nova, não em um status antigo.

### Se a primeira criação falhar por IAM na demo já registrada

Antes de repetir, abra o erro real do `apply` e confira se houve criação parcial.
Se a tentativa terminou com `UnauthorizedOperation` em `CreateSecurityGroup`
e foi iniciada com a política anterior, atualize a `main` e execute:

```bash
bash labs/iacstack-ec2-demo.sh repair-iam
```

O comando só atualiza a policy temporária da demo na role existente, com
os IDs do perfil preparado. Não regrava o perfil, não troca a revisão
GitOps, não executa Terraform e não reinicia o workflow. Ele exige uma
tentativa em falha terminal. Não adicione `PowerUserAccess`.

Depois de conferir o erro e o estado, solicite uma **nova** execução
pelo IaC Stack v0.1.0, sem reusar o apply ou a aprovação anterior:

```bash
workflow="$(kubectl -n platform-system get iacstack iacstack-ec2-demo \
  -o jsonpath='{.status.execution.workflow}')"
kubectl -n platform-system annotate iacstack iacstack-ec2-demo \
  "iacstack.io/retry-execution=${workflow:?}" --overwrite
```

Use o contexto do Hub. Se houve criação parcial, revise o **novo plan**
e a decisão de política; não force autorização nem apague state.

### Retry automático

A stack ativa tenta novamente **uma única vez após um minuto** em caso de falha.
A nova tentativa gera outro plan e volta a passar pela política. Um bloqueio
do OPA ou uma aprovação rejeitada não entra no retry automático. Confira
`status.execution.nextRetryAt` antes de solicitar retry manual: não agende
uma tentativa adicional se já houver uma pendente. Se houve criação parcial,
revise o novo plan e não force apply. O destroy continua sem retry automático.

## 4. Provocar apenas drift de descrição e aprovar o plano

Use os outputs `security_group_id` e `egress_rule_id` ou consulte os IDs na
AWS. Antes de mudar, confirme que ambos pertencem a esta execução, que o SG está
na VPC escolhida, que a regra é de egresso, que tem o CIDR reservado
`192.0.2.0/24` e a descrição `IaC Stack demo: managed egress`, e que o
SG tem a tag `IacStackDemo=iacstack-ec2-demo`. Pare se qualquer detalhe divergir.

```bash
aws_hub() { aws --profile platform-hub --region "${HUB_REGION:-us-east-1}" --no-cli-pager "$@"; }
SG_ID='<sg-id-da-demo>'
RULE_ID='<sgr-id-da-demo>'
aws_hub ec2 describe-security-groups --group-ids "$SG_ID" \
  --query 'SecurityGroups[0].{Id:GroupId,Vpc:VpcId,Tags:Tags}'
aws_hub ec2 describe-security-group-rules --security-group-rule-ids "$RULE_ID" \
  --query 'SecurityGroupRules[0].{Group:GroupId,Egress:IsEgress,Cidr:CidrIpv4,Protocol:IpProtocol,Description:Description}'
aws_hub ec2 update-security-group-rule-descriptions-egress --group-id "$SG_ID" \
  --security-group-rule-descriptions "SecurityGroupRuleId=$RULE_ID,Description=IaC Stack demo: CLI drift"
```

Esse [comando da AWS CLI](https://docs.aws.amazon.com/cli/latest/reference/ec2/update-security-group-rule-descriptions-egress.html)
não altera a conectividade. Não faça outro commit nesta etapa. O manifesto da
demo solicita checagem a cada minuto; confira a configuração e use o horário
do último check no status. Há ainda o tempo de fila e execução do `plan`.

Na nova execução, confirme que o plano corrige **somente** a descrição. No
Argo CD, a Application pode continuar `Synced`: o manifesto não mudou. Com
o health check ativo, observe a stack `Degraded` durante o drift pendente.
Se o badge não aparecer, não o trate como validado: mostre a stack com
`driftPending` e a execução aguardando aprovação no Argo Workflows.

No relatório de política do novo Workflow, confira `RequireApproval` e o
nó `approval` suspenso. O refresh pode normalizar as tags ausentes do volume
raiz da EC2 para um mapa vazio. A política ignora essa diferença somente
quando todos os demais campos permanecem iguais. Revise o plano e confirme que o Workflow e a revisão
são os esperados. No nó `approval`, use **Resume**, escolha **Approve** e
confirme apenas se o plano for a restauração da descrição. Não use Resume
genérico, não altere status na mão nem aprove uma execução diferente. Se
não houver o gate/decisão esperados, pare sem aprovar.

Após `apply`, repita o `describe-security-group-rules` e confira a descrição
original. Rode `bash labs/iacstack-ec2-demo.sh status` e confirme a tentativa
concluída e o drift resolvido. Com o health check ativo, o recurso volta a
`Healthy` e a sincronização do manifesto segue `Synced`.

## 5. Limpar e confirmar

```bash
bash labs/iacstack-ec2-demo.sh down
```

Se ainda houver recursos, a primeira execução solicita **destroy governado**.
Revise a execução correta no Argo Workflows e aprove apenas o destroy dos
recursos dedicados desta demo. Confirme `Destroyed`/resultado verificado e a
ausência da EC2, do volume e do security group na conta. Rode `down` novamente
para remover os componentes da demo após a verificação. Se falhar, preserve
runtime, intenção e state e investigue. Nunca apague o CR, a Application ou
o state para substituir o destroy, nem force finalizers.

Feche o port-forward. Se publicou a UI, remova o Service e aguarde a exclusão
do NLB com `bash labs/argo-ui-preview.sh down`. Se também for desmontar o Hub,
siga os guias de [teardown do IaCStack](../control-plane/iacstack/teardown.md),
[Argo Workflows](../workflow-plane/argo-workflows/teardown.md) e
[Hub](../workflow-plane/argocd/hub/teardown.md) nessa ordem; o bucket/state
não é descartado por este lab.

**Aceite da demo:** os dois caminhos da política precisam ser observados na
mesma stack e revisão. Um lint local ou o resultado do Simulator não prova
o fluxo acima no EKS. A gravação só deve chamar este caminho de validado
depois do ensaio real na sandbox.
