# GitOps Bridge — módulo Terraform

Módulo genérico que materializa metadados não secretos no AWS SSM Parameter Store.
A **raiz da stack** seleciona a allowlist de parâmetros e seu prefixo exclusivo.
Network e EKS permanecem módulos de infraestrutura independentes.

O provider AWS herdado da raiz resolve conta, região e AssumeRole; o módulo não
assume outra identidade, não usa AWS CLI e não acessa state de outra stack.
O recurso nativo aws_ssm_parameter participa do mesmo plan, OPA, apply,
state, locking, drift e destroy dos recursos de origem. O Workflow e o Controller
não possuem etapas ou contratos específicos de Bridge.

A flag enabled controla a existência dos parâmetros, não apenas futuras escritas.
Remover uma chave ou desligar a flag propõe delete, sujeito à governança da stack.
Destroy aprovado remove os parâmetros gerenciados; Retain preserva state e recursos.
Parâmetros preexistentes fora do state exigem revisão e importação explícita,
nunca sobrescrita automática. A publicação ocorre no apply, antes do Verify;
consumidores dependentes devem aguardar Ready. SSM não fornece publicação
atômica de múltiplas chaves nem impede que um consumidor observe atualização parcial.

Não publicar tokens, senhas, kubeconfig, state ou plan. A seleção de valores
não sensíveis é responsabilidade da raiz e da revisão do plan. Não usar
nonsensitive para contornar essa classificação. Este módulo usa String/Standard;
segredos exigem contrato próprio.

[Fluxo e critérios de aceite](../../../docs/flows/gitops-bridge.md)

[Implementação](main.tf) · [Entradas](variables.tf) · [Saídas](outputs.tf) · [Versões](versions.tf) · [Testes](tests/bridge.tftest.hcl)
