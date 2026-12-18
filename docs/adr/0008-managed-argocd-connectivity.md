# ADR-0008 — Argo CD central gerenciado e conectividade entre VPCs

[← Decisões](README.md) · [Arquitetura](../architecture.md) · [Roadmap](../learning-roadmap.md)

**Status:** aceito — capability ativa no Hub, aceite ponta a ponta da trilha UAT atual ainda pendente.

## Contexto

A POC possui três contas AWS (Platform, UAT e PROD), cada uma com sua VPC isolada e saída via NAT Gateway. Não haverá VPC Peering nem Transit Gateway entre elas. Os endpoints privados atendem ao tráfego interno dos clusters. O Hub e o Management da UAT aceitam conexões públicas IPv4 (`0.0.0.0/0`) no lab descartável para evitar mudanças a cada troca do IP do operador. A autenticação, as Access Entries e o RBAC continuam obrigatórios. O tráfego GitOps entre VPCs continua dependendo da conectividade gerenciada da capability, não desse acesso público.

## Decisão

- No Hub EKS Auto Mode, adotar **Amazon EKS Capability for Argo CD** como Argo CD central e mecanismo de acesso GitOps às APIs privadas dos EKS em Platform, UAT e PROD. Trata-se de uma capability gerenciada, não de um EKS Managed Add-on nem de uma função exclusiva do Auto Mode.
- Registrar explicitamente o Hub e o Management de cada Spoke no Argo central por ARN. PCI e Non-PCI são destinos do Argo local e usam o endpoint HTTPS privado do EKS, não o ARN. Criar Access Entries nos destinos para a IAM Capability Role da conta Platform e conceder RBAC adequado ao escopo. O serviço AWS fornece conectividade gerenciada; a CLI ou o Secret de cluster apenas registra o destino.
- No Hub, declarar uma Application por componente. Na Etapa 16, o Hub cadastra o Management e entrega Argo local e ESO. O Argo local registra PCI e Non-PCI com os metadados do Bridge. ApplicationSets ficam como evolução para distribuir add-ons entre destinos já cadastrados. No Hub descartável, os quatro AppProjects (`control-plane`, `workflow-plane`, `data-plane`, `observability-plane`) são organizacionais e permitem qualquer origem, destino e tipo de recurso. Antes da delegação ou do registro das spokes, revisar as restrições dos AppProjects e permissões de destino para limitar o alcance.
- Manter Argo CD local no Management EKS de cada Environment para Domain Applications, com acesso aos EKS de sua própria VPC conforme autorização. O Argo central instala e mantém sua configuração-base; nenhum recurso terá dois reconciliadores GitOps.
- Argo Workflows e IaC Stack Controller são autogerenciados no Hub. Crossplane está fora da trilha atual; a entrega de aplicações com Helm e Argo CD local é descrita no [ADR-0013](0013-helm-application-delivery.md). A conectividade da capability não é um túnel genérico para Pods, kubectl, bancos de dados ou telemetria. Fluxos de observabilidade e acesso operacional privado exigem soluções próprias. A consulta de Loki e Tempo pelo Grafana usa PrivateLink conforme o [ADR-0010](0010-observability-topology.md).

## Implementação e evidências

| Etapa | Entrega e aceite |
| --- | --- |
| 01–02 | Provisionar a capability com IAM Identity Center, confirmar acesso operacional, registrar o Hub por ARN e validar o primeiro sync com AppProject. |
| 03–04 | Instalar a API e o runtime do IaCStack e aplicar o AppProject da UAT no Hub. |
| 15–16 | Criar Management, PCI e Non-PCI. Cadastrar Management por ARN no Hub e cadastrar os dois destinos privados no Argo local. Validar conectividade e autorização por destino. |
| 30–31 | Validar isolamento de PCI/Non-PCI na UAT e repetir os controles antes de habilitar PROD. |

O registro declarativo da capability gerenciada usa Secret em `argocd` com label `argocd.argoproj.io/secret-type: cluster` e `stringData.server` igual ao ARN do EKS, não à URL da API. No Hub descartável, o Terraform associa `AmazonEKSClusterAdminPolicy` à Access Entry automática da capability. Esta autorização administrativa é exclusiva do Hub da POC e não é o baseline das spokes; o RBAC de UAT/PROD será validado nas etapas correspondentes. O aceite do novo modelo no Hub limpo permanece pendente. Não versionar identificadores reais fora das exceções previstas em AGENTS.md. Esta decisão não autoriza criação ou alteração de recursos AWS.

## Alternativas

VPC Peering/TGW não atendem à premissa de isolamento. Argo CD Agent introduziria outro componente e endpoint de comunicação; não será necessário para o fluxo escolhido. O Argo CD autogerenciado atende aos destinos locais dos Management EKS.

## Referências

- [AWS — Registro de clusters EKS, privados e cross-account](https://docs.aws.amazon.com/eks/latest/userguide/argocd-register-clusters.html)
- [AWS — Criação da capability Argo CD](https://docs.aws.amazon.com/eks/latest/userguide/create-argocd-capability.html)
- [AWS — Comparação com Argo CD autogerenciado](https://docs.aws.amazon.com/eks/latest/userguide/argocd-comparison.html)
