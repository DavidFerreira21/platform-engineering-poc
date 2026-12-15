# ADR-0001 — API e modelo de contratos

**Estado:** decisão vigente, com API IaCStack validada no Hub local · **Data:** 19/11/2026

**Decisão:** Kubernetes API Server é a API oficial dos contratos técnicos Kubernetes-native; não exigir uma REST API paralela. **Entity** é identidade organizacional; **Environment** é destino UAT/PROD com conta AWS; **Domain** é unidade lógica de ownership, negócio e consumo de infra/aplicações. Os três começam como registros YAML validados no Git, **não CRDs/XRDs**. **Capability** é uma oferta técnica. As primeiras ofertas de domínio estão planejadas via IaC Stack, começando por `ObjectStorage`. A experiência anterior de Crossplane ficou fora da trilha ativa ([ADR-0011](0011-iacstack-central-first.md)). Não criar `CapabilityClaim` genérico.

**Por quê.** O registro lógico define identidade e ownership. O namespace materializa o Domain no cluster autorizado. Um mesmo Domain pode solicitar Capabilities em UAT e PROD. Cada solicitação de infraestrutura e entrega de aplicação segue seu fluxo de revisão e reconciliação.

**Consequências.** O pipeline valida o Environment e resolve a conta e a identidade autorizadas antes de aplicar uma Capability. Solicitações federadas também validam o Domain e seu ownership. Os registros YAML ficam no Git para consulta. O Argo CD central sincroniza os CRs Kubernetes. Um controller de lifecycle de contas depende de uma necessidade futura.

**Sequência.** As Etapas 03–04 instalam a API e o runtime do `IaCStack`. O Simulator é um exercício opcional com dados fictícios. A Etapa 13 usa o cadastro UAT para resolver o destino autorizado antes do plan. As primeiras Capabilities são exercícios do Platform Team em UAT. O contrato de Domain, incluindo ownership e Environments permitidos, entra na Etapa 34, antes da primeira solicitação federada. [Roteiro](../learning-roadmap.md)

[Arquitetura](../architecture.md) · [Índice](README.md)
