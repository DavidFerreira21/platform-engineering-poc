# Etapa 04 — API do TerraformStack

[← Etapa 03](03-argo-workflows.md) · [Etapa 05 →](05-terraformstack-runtime.md)

## Objetivo

Publicar o CRD `TerraformStack`, criado para esta POC, e validar seu schema na API do Hub. O CRD é o contrato que o controller usa para observar a intenção de infraestrutura, acionar a execução de Terraform via Argo Workflows e atualizar o status do recurso. [Fluxo do TerraformStack](../docs/flows/terraformstack.md)

## O que será feito

Aplicar o CRD canônico e validar os exemplos do Simulator na API.

## Por que fizemos assim

O Platform Team publica o contrato com a identidade do operador. O dry-run valida os exemplos antes de iniciar o controller.

## 1. Aplicar e validar o CRD

```bash
hub apply -f control-plane/terraformstack/crd
hub wait --for=condition=Established crd/terraformstacks.platform.example.io --timeout=120s
hub apply --dry-run=server -k control-plane/terraformstack/examples/simulator
```

## O que observar

O CRD fica `Established` e os dois exemplos passam no dry-run.
