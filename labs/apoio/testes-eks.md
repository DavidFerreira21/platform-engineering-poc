# Testes manuais no EKS

Execute somente a seção que precisar, depois de instalar o componente. Os procedimentos não são disparados por `make up` e não bloqueiam a trilha. Workloads de teste podem gerar custos; limpar apenas os recursos criados pelo teste.

Na raiz do repositório, com a sessão AWS e o contexto do Hub já autorizados:

```bash
region="${HUB_REGION:-us-east-1}"
hub_arn="$(aws --profile platform-hub --region "$region" eks describe-cluster --name platform-hub --query cluster.arn --output text)"
```

## Hub e Argo CD

Para exercitar o primeiro sync, use o [procedimento com ConfigMap](primeiro-sync-argo-cd.md). Ele não é necessário para instalar o Argo Workflows.

### Workload HTTP de teste

Com o Hub e o contexto conferidos, criar um Pod descartável para testar que a imagem é baixada, que o Pod é agendado e que o DNS do cluster e a saída HTTP funcionam:

```bash
kubectl --context "${hub_arn:?}" -n default run hub-network-smoke --image=busybox:1.37.0 --restart=Never --command -- \
  sh -ec 'nslookup kubernetes.default.svc.cluster.local; wget -q -O /dev/null http://example.com'
kubectl --context "${hub_arn:?}" -n default wait --for=jsonpath='{.status.phase}'=Succeeded pod/hub-network-smoke --timeout=8m
kubectl --context "${hub_arn:?}" -n default logs hub-network-smoke
kubectl --context "${hub_arn:?}" get nodes
```

Se o Pod ficar em `Pending`, consultar `kubectl --context "${hub_arn:?}" -n default describe pod hub-network-smoke` e `kubectl --context "${hub_arn:?}" get nodeclaims`. Se o teste falhar depois de agendado, conferir os logs do Pod. Ao terminar, remover apenas o Pod de teste:

```bash
kubectl --context "${hub_arn:?}" -n default delete pod hub-network-smoke --ignore-not-found
```

## Argo Workflows

O [manifest do exercício](../../workflow-plane/argo-workflows/demo/workflow.yaml) usa a ServiceAccount criada pelo chart e um Pod BusyBox.

```bash
kubectl --context "${hub_arn:?}" -n argo-workflows get serviceaccount argo-workflow
kubectl --context "${hub_arn:?}" create -f workflow-plane/argo-workflows/demo/workflow.yaml
kubectl --context "${hub_arn:?}" -n argo-workflows wait --for=jsonpath='{.status.phase}'=Succeeded workflow/hub-workflow-smoke --timeout=240s
kubectl --context "${hub_arn:?}" -n argo-workflows logs -l workflows.argoproj.io/workflow=hub-workflow-smoke -c main
```

Se falhar, consultar `kubectl --context "${hub_arn:?}" -n argo-workflows describe workflow hub-workflow-smoke` e os Pods do Workflow. Antes de repetir, limpar a execução anterior.

### Limpeza

```bash
kubectl --context "${hub_arn:?}" -n argo-workflows delete workflow hub-workflow-smoke --ignore-not-found --wait=true --timeout=120s
```

Para desmontar também o componente, seguir o [teardown do Argo Workflows](../../workflow-plane/argo-workflows/teardown.md) antes de desmontar o Hub.

## IaC Stack

Para exercitar plan, política, aprovação e lifecycle, use o [Simulator](iacstack-simulator.md). Para checar o runtime:

```bash
kubectl --context "${hub_arn:?}" -n platform-system get deployment iacstack-controller
kubectl --context "${hub_arn:?}" -n platform-system get lease iacstack-controller.iacstack.io
kubectl --context "${hub_arn:?}" -n argo-workflows get workflowtemplate iacstack
kubectl --context "${hub_arn:?}" -n platform-system get role,rolebinding iacstack-executor-claim
```

### API: exemplos e defaults

Os [exemplos do Simulator](../../control-plane/iacstack/examples/simulator/stacks.yaml) são usados no exercício opcional do Simulator. Os [fixtures de validação](../../control-plane/iacstack/examples/validation/valid.yaml) são exclusivos para dry-run; nunca sincronizar esse diretório pelo Argo CD.

```bash
kubectl --context "${hub_arn:?}" apply --dry-run=server -k control-plane/iacstack/examples/simulator
kubectl --context "${hub_arn:?}" create --dry-run=server -f control-plane/iacstack/examples/validation/valid.yaml -o yaml
```

O servidor deve aceitar os exemplos e retornar `spec.sourceRef.version: latest`, `spec.suspend: false`, `spec.lifecycle.destroy: false` e `spec.lifecycle.deletionPolicy: Retain`. Os defaults de lifecycle também se aplicam quando o bloco é omitido. A resolução da revisão Git e a autorização de apply/destroy são responsabilidades do runtime, não do schema.

### API: rejeições

Executar os comandos separadamente. Ambos devem falhar com erro de validação do campo indicado, não com erro de autenticação, conectividade ou discovery.

```bash
kubectl --context "${hub_arn:?}" create --dry-run=server -f control-plane/iacstack/examples/validation/invalid-source.yaml
```

Esperado: ausência de `spec.sourceRef.path`.

```bash
kubectl --context "${hub_arn:?}" create --dry-run=server -f control-plane/iacstack/examples/validation/invalid-path.yaml
```

Esperado: rejeição do segmento `..` pela regra CEL.

## Crossplane

O [exercício LabMessage](../historico/08-crossplane-gitops.md) registra a evidência histórica de reconciliação, drift e prune. Não faz parte do aceite da trilha ativa.

## Spoke Foundation

Não há um segundo apply de cluster nesta etapa. Depois do `Ready` da Spoke Foundation, conferir na conta UAT:

```bash
aws --profile entity-a-uat eks describe-cluster --name entity-a-uat-management --query 'cluster.{status:status,version:version,private:resourcesVpcConfig.endpointPrivateAccess,public:resourcesVpcConfig.endpointPublicAccess,cidrs:resourcesVpcConfig.publicAccessCidrs,subnets:resourcesVpcConfig.subnetIds}' --output table
aws --profile entity-a-uat ssm get-parameters-by-path --path /platform/entity-a/uat/spoke-foundation --recursive --query 'Parameters[].Name' --output table
```

Esperado: Management `ACTIVE`, API privada habilitada e acesso público IPv4 `0.0.0.0/0`, três subnets de Management e sete parâmetros no prefixo autorizado. Confirmar identidade, custos e persistência dos parâmetros. A Etapa 15 exige um segundo plano para os workloads. Testar kubectl com a identidade IAM autorizada. O Argo CD central registra o Management por ARN e Access Entry; não depende da entrada pública do operador. PCI e Non-PCI permanecem só privados.

