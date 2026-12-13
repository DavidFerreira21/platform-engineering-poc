# ADR-0008 — Argo CD central gerenciado e conectividade entre VPCs

[← Decisões](README.md) · [Arquitetura](../architecture.md) · [Roadmap](../learning-roadmap.md)

**Status:** aceito — capability ativa no Hub, sync do Hub e multicluster pendentes.

## Contexto

A POC possui três contas AWS (Platform, UAT e PROD), cada uma com sua VPC isolada e saída via NAT Gateway. Não haverá VPC Peering nem Transit Gateway entre elas. Os endpoints privados atendem ao tráfego interno dos clusters. Durante o bootstrap, o operador pode acessar o endpoint público do Hub por um CIDR restrito. O Management da UAT também pode receber kubectl pela API pública IPv4 (`0.0.0.0/0`) no lab descartável, com autenticação e RBAC mantidos. O tráfego GitOps entre VPCs continua dependendo da conectividade gerenciada da capability, não desse acesso público.

## Decisão

- No Hub EKS Auto Mode, adotar **Amazon EKS Capability for Argo CD** como Argo CD central e mecanismo de acesso GitOps às APIs privadas dos EKS em Platform, UAT e PROD. Trata-se de uma capability gerenciada, não de um EKS Managed Add-on nem de uma função exclusiva do Auto Mode.
- Registrar explicitamente o Hub e os clusters remotos por ARN. Criar Access Entries nos destinos para a IAM Capability Role da conta Platform e conceder RBAC adequado ao escopo. O serviço AWS fornece conectividade gerenciada; a CLI ou o Secret de cluster apenas registra o destino.
- No Hub, declarar uma Application por componente. Na Etapa 16, usar ApplicationSets com labels de Entity, Environment e perfil para distribuir add-ons nos destinos cadastrados. No Hub descartável, os quatro AppProjects (`control-plane`, `workflow-plane`, `data-plane`, `observability-plane`) são organizacionais e permitem qualquer origem, destino e tipo de recurso. Antes da delegação ou do registro das spokes, revisar as restrições dos AppProjects e permissões de destino para limitar o alcance.
- Manter Argo CD local no Management EKS de cada Environment para Domain Applications, com acesso aos EKS de sua própria VPC conforme autorização. O Argo central instala e mantém sua configuração-base; nenhum recurso terá dois reconciliadores GitOps.
- Crossplane, Argo Workflows e IaC Stack Controller permanecem autogerenciados no Hub. A conectividade da capability não é um túnel genérico para Pods, kubectl, bancos de dados ou telemetria. Fluxos de observabilidade e acesso operacional privado exigem soluções próprias. A consulta de Loki e Tempo pelo Grafana usa PrivateLink conforme o [ADR-0010](0010-observability-topology.md).

## Implementação e evidências

| Etapa | Entrega e aceite |
| --- | --- |
| 01–02 | Provisionar a capability com IAM Identity Center, confirmar acesso operacional, registrar o Hub por ARN e validar o primeiro sync com AppProject. |
| 03–10 | Adequar os AppProjects e destinos do catálogo, instalar os blocos e consolidar os aceites do IaCStack e do Crossplane. |
| 14–16 | Criar Access Entries nos EKS de UAT, registrar ARNs e labels e sincronizar um recurso de teste por ApplicationSet. Comprovar acesso com endpoints privados e VPCs isoladas, além de negar acesso fora do escopo. Instalar Argo CD local e validar seus destinos na VPC UAT. |
| 30–31 | Repetir os controles para PCI e PROD antes de liberar os destinos; verificar separação de ownership, identidade, autorização e ausência de rotas entre VPCs. |

O registro declarativo usa Secret em `argocd` com label `argocd.argoproj.io/secret-type: cluster` e `stringData.server` igual ao ARN do EKS, não à URL da API. No Hub descartável, o Terraform associa `AmazonEKSClusterAdminPolicy` à Access Entry automática da capability. Esta autorização administrativa é exclusiva do Hub da POC e não é o baseline das spokes; o RBAC de UAT/PROD será validado nas etapas correspondentes. O aceite do novo modelo no Hub limpo permanece pendente. Não versionar identificadores reais fora das exceções previstas em AGENTS.md. Esta decisão não autoriza criação ou alteração de recursos AWS.

## Alternativas

VPC Peering/TGW não atendem à premissa de isolamento. Argo CD Agent introduziria outro componente e endpoint de comunicação; não será necessário para o fluxo escolhido. O Argo CD autogerenciado atende aos destinos locais dos Management EKS.

## Referências

- [AWS — Registro de clusters EKS, privados e cross-account](https://docs.aws.amazon.com/eks/latest/userguide/argocd-register-clusters.html)
- [AWS — Criação da capability Argo CD](https://docs.aws.amazon.com/eks/latest/userguide/create-argocd-capability.html)
- [AWS — Comparação com Argo CD autogerenciado](https://docs.aws.amazon.com/eks/latest/userguide/argocd-comparison.html)
