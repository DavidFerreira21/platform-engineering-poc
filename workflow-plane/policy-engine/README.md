# Policy Engine — módulos e perfis

[← Workflow Plane](../README.md) · [IaCStack](../../docs/flows/iacstack.md)

O OPA avalia o JSON do Terraform plan e o contexto resolvido pela pipeline. O WorkflowTemplate é genérico: não contém regras de Network, EKS ou de outros produtos.

## Organização

- [engine/decision.rego](engine/decision.rego): contrato de saída, agregação, cobertura e precedência.
- [profiles/profiles.yaml](profiles/profiles.yaml): composição dos perfis ativos: Simulator, IAM, Network, EKS, ObjectStorage, Database, Observability e demo EC2.
- [modules/common/policy.rego](modules/common/policy.rego): regras transversais obrigatórias.
- [modules/iam/policy.rego](modules/iam/policy.rego), [modules/network/policy.rego](modules/network/policy.rego) e [modules/eks/policy.rego](modules/eks/policy.rego): limites de cada state da UAT. IAM restringe as roles e vínculos de policy; EKS não cria as roles.
- [modules/object-storage/policy.rego](modules/object-storage/policy.rego) e [modules/database/policy.rego](modules/database/policy.rego): bucket privado com TLS obrigatório e Aurora pequeno, privado e alcançável apenas pelas sub-redes PCI consultadas no plano. Quando o Terraform registra as leituras em `prior_state.values` e omite as fontes de dados em `planned_values`, os perfis Database e Observability exigem um plano completo, sem leituras adiadas e com as fontes declaradas na configuração. A política confere os caminhos SSM, a VPC, o ID e o CIDR de cada sub-rede antes de pedir aprovação.
- [modules/observability/policy.rego](modules/observability/policy.rego) valida o AMP, os buckets privados e o acesso ao Gateway. Cada regra TCP 30417 precisa apontar para o security group do Management e corresponder à sub-rede privada do respectivo grupo PCI ou Non-PCI da UAT no índice publicado pelo SSM.
- [modules/spoke-foundation/policy.rego](modules/spoke-foundation/policy.rego): política histórica, sem slot ativo na pipeline.
- [modules/simulator/policy.rego](modules/simulator/policy.rego): regras do exercício local, com CIDR, identidade do ConfigMap e drift.
- [modules/bridge/policy.rego](modules/bridge/policy.rego): cobertura explícita dos parâmetros SSM gerenciados pelo módulo Terraform, allowlist e proteção de remoção.
- [kustomization.yaml](kustomization.yaml): pacote imutável de políticas para o Workflow.

## Criar um módulo

Cada módulo utiliza um package `policy_modules.<nome>` e publica `result` com `decision`, `reason` e `covered` (lista de endereços Terraform validados). As decisões aceitas são AutoApply, RequireApproval, Deny, NotApplicable e Error. Um módulo transversal pode impor uma restrição sem cobrir recursos. NotApplicable não autoriza mudanças. O engine exige cobertura explícita de todos os recursos alterados. Módulos futuros devem tratar somente seu escopo, inclusive recursos mistos e endereços não reconhecidos.

## Criar um perfil

O Platform Team adiciona os módulos ao pacote Kustomize e ao perfil ativo em YAML. Perfis ativos e exemplo de extensão:

```yaml
profiles:
  network:
    - common
    - network
    - bridge
  eks:
    - common
    - eks
    - bridge
  network-xpto:
    - common
    - network
    - xpto
```

Os perfis `iam`, `network`, `eks`, `object-storage`, `database` e `observability` exigem aprovação humana para mudanças, inclusive para parâmetros SSM. O módulo `bridge` só cobre os nomes de metadados declarados de cada stack; senhas não entram nesse contrato. Cada módulo cobre apenas os recursos de seu próprio state. O perfil `network-xpto` é ilustrativo. O [perfil de execução confiável da UAT](../argo-workflows/iacstack/aws-spoke.json) informa `policyProfile`; o consumidor não escolhe o perfil no CRD. Perfil ausente, módulo inválido, erro OPA e mudanças sem cobertura bloqueiam a execução. Error > Deny > RequireApproval > AutoApply; NoChanges é tratado pelo engine. Destroy continua exigindo aprovação.

## Rastreabilidade

A resposta do OPA vincula o plan JSON e o contexto por hashes. A pipeline valida a resposta e publica decisão, hash do plano e digest SHA-256 do pacote montado. ConfigMaps imutáveis com hash no nome preservam as regras usadas pelo Workflow; não remover versões ainda utilizadas por execuções ativas. O digest identifica o pacote, não substitui a autorização do plano. Para trocar o perfil ou o pacote de políticas, drene as execuções em curso e sincronize o WorkflowTemplate com seus ConfigMaps imutáveis.

## Testes

```bash
docker run --rm -v "$PWD/workflow-plane/policy-engine:/policy:ro" \
  openpolicyagent/opa:1.11.0-static test /policy/engine /policy/modules /policy/profiles -v
kubectl kustomize workflow-plane/argo-workflows/iacstack
```

Os testes do Simulator preservam os cenários originais e verificam composição, precedência, perfil inválido e ausência de cobertura. O [exercício opcional do Simulator](../../labs/apoio/iacstack-simulator.md) é o aceite de integração.
