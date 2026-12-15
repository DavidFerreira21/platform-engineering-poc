# API do IaC Stack — validação e evidências

[Voltar à instalação](../03-iacstack-crd.md)

## Por que fizemos assim

O [CRD da release](https://github.com/iacstack/iac-stack-controller/blob/v0.1.0/config/crd/iacstack.yaml) estende a API Kubernetes com o tipo `iacstack.io/v1alpha1`, `kind: IaCStack`. O CRD é cluster-scoped, mas cada instância é namespaced. O schema OpenAPI define campos, tipos e defaults; CEL restringe os caminhos da fonte. O subrecurso `/status` permite ao controller publicar o resultado sem alterar a intenção declarada em `spec`.

Esta etapa usa um Hub limpo. `spec.inputs` encaminha os parâmetros declarados ao workflow. `spec.lifecycle.deletionPolicy` usa `Retain` por padrão e aceita `Destroy` para solicitar teardown governado na exclusão do CR.

Instalar o CRD não instala o controller nem executa Terraform. O controller Go e a integração com Argo Workflows entram na Etapa 04; a execução real do Simulator, no exercício do Simulator. [Contrato](../../docs/flows/iacstack.md) · [Execution Contract](../../docs/flows/iacstack-execution-contract.md).

## O que observar

Validação funcional opcional: [testes manuais no EKS](testes-eks.md#iac-stack).

## Limpar o exercício

Não há fixtures persistidos a remover. Preservar a Application e o CRD para a instalação do runtime e o Simulator opcional. Para desmontar a API, seguir o [teardown do IaCStack](../../control-plane/iacstack/teardown.md#etapa-03--remover-a-api) somente após resolver os consumidores e o runtime.

## Evidências

A POC usa o schema oficial fixado pela release. O sync desse overlay, o dry-run dos exemplos e o teardown ainda precisam de aceite em um Hub EKS limpo.
