# Etapa 04 — API do TerraformStack

[← Etapa 03](03-argo-workflows.md) · [Etapa 05 →](05-terraformstack-runtime.md)

## Objetivo

Instalar o CRD `TerraformStack` no Hub. O TerraformStack foi criado para esta POC e estende a API do Kubernetes com um tipo de recurso que declara a infraestrutura desejada. Um controller próprio, escrito em Go, observa esses recursos, coordena as execuções do Terraform via Argo Workflows e publica o resultado no `status` da stack. [Documentação do TerraformStack](../docs/flows/terraformstack.md)

## O que será feito

Aplicar o CRD canônico e validar os exemplos do Simulator na API.

## Por que fizemos assim

Adotamos uma abordagem Kubernetes-first para experimentar o ciclo de vida do Terraform pela API do Kubernetes. A declaração da stack serve de referência para o controller coordenar o plano, a aplicação autorizada de mudanças e as checagens periódicas do estado real para detectar drift.

Nesta etapa, publicamos o contrato e usamos o dry-run do servidor para verificar se a API aceita os exemplos. A instalação do controller e da pipeline vem na [Etapa 05](05-terraformstack-runtime.md).

## 1. Aplicar e validar o CRD

```bash
hub apply -f control-plane/terraformstack/crd
hub wait --for=condition=Established crd/terraformstacks.platform.example.io --timeout=120s
hub apply --dry-run=server -k control-plane/terraformstack/examples/simulator
```

## O que observar

O CRD fica `Established` e os dois exemplos passam no dry-run.
