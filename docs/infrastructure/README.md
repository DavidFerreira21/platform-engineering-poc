# Infraestrutura AWS da POC

[← Índice da documentação](../README.md) · [Arquitetura de plataforma](../architecture.md) · [Estado da POC](../learning-roadmap.md#estado-da-poc)

Aqui está a infraestrutura física: **onde ficam os recursos AWS, o que roda nos clusters e como cada conexão é autorizada**. Para responsabilidades, contratos e jornadas da plataforma, veja a [arquitetura lógica](../architecture.md).

| Vista | O que mostra | Fonte editável |
| --- | --- | --- |
| [Hub](#conta-plataforma-hub) | Conta Plataforma, rede, cluster central, execução Terraform e consulta de observabilidade | [Fonte draw.io](diagrams/infra-hub-aws.drawio) |
| [Spoke UAT](#conta-da-spoke-uat) | Rede, três clusters, aplicações, dados e ingestão de telemetria | [Fonte draw.io](diagrams/infra-spoke-uat-aws.drawio) |
| [Conectividade](#caminhos-de-rede-e-de-acesso) | GitOps, APIs AWS e consulta privada de observabilidade entre contas | [Fonte draw.io](diagrams/infra-conectividade-aws.drawio) |

A conta **Plataforma** tem o Hub. **UAT** e **PROD** têm contas e VPCs distintas no desenho-alvo; só a UAT foi exercitada. O Hub e a Spoke UAT são descartáveis. Os diagramas omitem IPs, CIDRs concretos e identificadores de conta. Para editar, baixe o arquivo `.drawio` da vista correspondente e abra no diagrams.net.

**Como ler o estado:** no último ciclo, Hub, Spoke UAT, aplicações de teste e parte da telemetria foram observados na AWS e desmontados. A consulta central pelo Grafana e a entrada do Argo Workflows por Gateway API precisam de aceite na revisão nova. PROD e isolamento PCI completo continuam planejados. [Evidências e próximos aceites](../learning-roadmap.md#estado-da-poc)

## Conta Plataforma: Hub

![VPC do Hub em três AZs, com sub-redes de aplicação, banco e balanceadores e serviços de conta](diagrams/infra-hub-aws.svg)

| Grupo | Sub-redes | Uso e rotas |
| :--- | :--- | :--- |
| Aplicação | 3 privadas, uma por AZ | Nós do Hub EKS Auto Mode. Saída pelo NAT Gateway regional e Internet Gateway. A rota para S3 usa um endpoint Gateway. |
| Database | 3 privadas, uma por AZ | Rede reservada, sem rota padrão de saída. A fundação do Hub não cria banco. |
| Load balancer | 3 públicas, uma por AZ | Rota direta ao Internet Gateway. Descoberta para o ALB público da interface do Argo Workflows, publicado antes da UAT no fluxo `make all`. Os nós do Hub não ficam nessas sub-redes. |

Argo Workflows e IaC Stack Controller rodam no Hub. O [EKS Auto Mode](https://docs.aws.amazon.com/eks/latest/userguide/automode.html) gerencia a infraestrutura do cluster, incluindo nós e integração com balanceadores; é o modo adotado no Hub e na UAT. A [EKS Capability for Argo CD](https://docs.aws.amazon.com/eks/latest/userguide/argocd.html) executa o Argo CD no plano gerenciado da AWS. Na POC, ela é associada ao Hub e sincroniza o Management UAT sem rodar nos nós do Hub. O Hub mantém a API privada e aceita conexões públicas IPv4 (`0.0.0.0/0`) no lab descartável para simplificar o acesso com IP dinâmico. IAM e RBAC continuam ativos.

S3 e IAM são recursos da conta, não recursos alocados nas sub-redes. O bucket de state do bootstrap é separado do bucket central de state e artifacts do IaC Stack, com chaves por destino e stack. A Pod Identity da ServiceAccount fornece a identidade de origem do executor para S3 e STS. O Managed Grafana é um workspace gerenciado: não é Pod do Hub. O anexo à VPC dá acesso às fontes privadas. Esse caminho é opt-in (Labs 26d–26e), com aceite AWS pendente.

**Código:** [Bootstrap do Hub](../../foundation/stacks/platform-hub/main.tf) · [Sub-redes públicas](../../foundation/modules/network/hub-public-lb.tf) · [Identidade e backend do executor](../../foundation/iam/executor/README.md)

## Conta da spoke: UAT

![VPC UAT com doze sub-redes privadas distribuídas em três AZs, EKS Management e dois clusters de workload](diagrams/infra-spoke-uat-aws.svg)

Os IaCStacks da UAT ficam em `contoso-bank-uat` no Hub, não nos clusters desta Spoke. A stack **Network** prepara uma VPC com quatro grupos de três sub-redes privadas, uma por AZ. **IAM** cria as roles de runtime e **EKS** cria os três clusters a partir dessa rede e dessas roles. As três stacks têm states separados.

| Grupo privado | Destino | Recorte atual |
| :--- | :--- | :--- |
| Management | EKS Auto Mode de gestão | Cluster criado pela stack EKS. Argo CD local e ESO entram no onboarding. OTel Gateway, Loki e Tempo concentram a ingestão da Spoke; a trilha 26a–26c já teve verificações na UAT. |
| Non-PCI | EKS de workloads Non-PCI | Cluster privado criado pela stack EKS; recebe Ping via Helm e Argo CD local. |
| PCI | EKS de workloads PCI | Cluster privado criado pela stack EKS; recebe Faturas via Helm e Argo CD local. A prova de isolamento fica para a Etapa 30. |
| Database | Banco gerenciado, como Aurora PostgreSQL | Sub-redes sem rota padrão; a Etapa 21 integra o Aurora com um writer à trilha `make all`. |

No perfil atual, o NAT Gateway **zonal** usa uma sub-rede pública adicional de egress na primeira AZ. Ela **não** entra na conta das doze privadas. A UAT acrescenta **três sub-redes públicas de ALB**, uma por AZ, com rota ao Internet Gateway; elas não atribuem IP público a nodes ou pods e não alteram a subnet do NAT. São 16 no total: 12 privadas, 1 egress de NAT e 3 de ALB. Management, Non-PCI e PCI têm saída via NAT e rota ao endpoint Gateway do S3. Database mantém rotas locais, sem rota padrão de saída. A separação em sub-redes organiza o placement, mas não comprova isolamento PCI: rotas, security groups e autorizações devem ser testados.

O Management mantém a API privada e habilita **API pública IPv4 acessível de qualquer origem no lab descartável de UAT**. IAM, Access Entry e RBAC continuam exigidos. Esse acesso público é do operador; não é uma dependência do Argo CD gerenciado e não se estende a PROD nem aos clusters de workload. A regra do Hub é independente e não mudou.

O [SSM Parameter Store](https://docs.aws.amazon.com/systems-manager/latest/userguide/what-is-a-parameter.html) armazena parâmetros de configuração hierárquicos. No GitOps Bridge, guarda IDs e listas de sub-redes, inclusive `network/public-lb-subnet-ids` para o acesso web opcional, em `network/`, ARNs das roles de runtime em `iam/` e nomes e endpoints em `eks/`. S3 e Aurora publicam metadados nos próprios prefixos. Não publicar credenciais, state ou kubeconfig. As roles que autorizam o executor na UAT já existem e ficam fora do ciclo.

**Código:** [IAM](../../foundation/stacks/iam/main.tf) · [Network](../../foundation/stacks/network/main.tf) · [Sub-redes e rotas](../../foundation/modules/network/main.tf) · [Raiz EKS da spoke](../../foundation/stacks/eks/main.tf)

## Inventário por finalidade

| Serviço e finalidade | Conta Plataforma | Conta Spoke UAT |
| --- | --- | --- |
| [Amazon S3](https://docs.aws.amazon.com/AmazonS3/latest/userguide/Welcome.html): armazenamento de objetos em buckets | S3 do bootstrap (chave `platform/hub/terraform.tfstate`); S3 separado para states e artefatos do IaC Stack após o bootstrap. O executor no Hub acessa o backend com credenciais temporárias. | IAM, Network, EKS e ofertas do Domain têm estados separados no backend autorizado. As roles de execução da UAT são preparadas no bootstrap da conta. |
| [Amazon Aurora](https://docs.aws.amazon.com/AmazonRDS/latest/AuroraUserGuide/CHAP_AuroraOverview.html): banco relacional gerenciado, aqui compatível com PostgreSQL | A Foundation não cria banco no Hub. | Aurora PostgreSQL guarda compras e fechamentos fictícios. O S3 de Faturas guarda PDFs privados, não state Terraform. |
| [EKS Pod Identity](https://docs.aws.amazon.com/eks/latest/userguide/pod-identities.html) e [AWS STS](https://docs.aws.amazon.com/IAM/latest/UserGuide/id_credentials_temp.html): identidade IAM por ServiceAccount e credenciais temporárias | O executor usa Pod Identity e assume as roles autorizadas da UAT por STS. | Faturas usa Pod Identity para acessar o bucket de PDFs e o segredo do banco. |
| [AWS Secrets Manager](https://docs.aws.amazon.com/secretsmanager/latest/userguide/intro.html): armazenamento e gestão de credenciais | Não é o backend de state nem o canal de metadados do Bridge. | Faturas lê diretamente a credencial gerenciada do Aurora. ESO lê os metadados do Parameter Store, não esse segredo. |
| [Amazon CloudWatch Logs](https://docs.aws.amazon.com/eks/latest/userguide/control-plane-logs.html): recebe e armazena logs | O EKS do Hub configura envio de logs de API, auditoria, autenticação, controller manager e scheduler; isso não habilita coleta de logs dos Pods. | Loki e Tempo persistem logs e traces em buckets S3 próprios, separados do bucket de Faturas e do state. |
| [Amazon Managed Service for Prometheus (AMP)](https://docs.aws.amazon.com/prometheus/latest/userguide/what-is-Amazon-Managed-Service-Prometheus.html): armazenamento e consulta de métricas compatíveis com Prometheus | Grafana consulta a API do AMP com uma role de leitura da UAT. | Os Collectors enviam métricas ao workspace da UAT. |
| [Amazon Managed Grafana](https://docs.aws.amazon.com/grafana/latest/userguide/what-is-Amazon-Managed-Service-Grafana.html): visualização gerenciada de fontes de dados | Workspace para consulta de métricas, logs e traces. Usa [anexo à VPC](https://docs.aws.amazon.com/grafana/latest/userguide/AMG-configure-vpc.html) para fontes privadas. Opt-in, com aceite AWS pendente. | Loki e Tempo são fontes de consulta; não precisam de outro workspace Grafana. |

[Backends e locking](../../foundation/stacks/README.md) · [Identidade do executor](../../foundation/iam/executor/README.md) · [Faturas e Ping](../../labs/22-uat-faturas.md)

## Caminhos de rede e de acesso

![GitOps pela conectividade gerenciada AWS, consulta via PrivateLink e execução Terraform pelas APIs AWS](diagrams/infra-conectividade-aws.svg)

| Origem → destino | Caminho e autorização | Precisa de rota entre VPCs? |
| :--- | :--- | :--- |
| Argo CD gerenciado → API do EKS Management UAT | Registro por **ARN**, Access Entry para a role da Capability e RBAC com escopo no destino. A AWS fornece o transporte gerenciado. | **Não.** Esse transporte não atende Pods, acesso humano nem telemetria. |
| Argo CD local → EKS Non-PCI/PCI | HTTPS à API privada na própria spoke. A stack EKS autoriza HTTPS dos CIDRs Management. As Access Entries e o RBAC restringem a identidade do Argo local ao destino e ao namespace autorizados. | **Não.** Precisa de acesso **dentro** da VPC da spoke. |
| Executor no Hub → APIs AWS da UAT | Pod Identity → STS → cadeia de roles da UAT → APIs regionais de EC2, EKS e SSM. | **Não.** Precisa alcançar as APIs AWS, não a API Kubernetes do cluster de destino. |
| Navegador → Argo Workflows | HTTPS no ALB público do Hub, preservando a autenticação do Argo. O acesso observado na AWS usava Ingress. Na revisão atual, `make all` publica o Hub com Gateway e HTTPRoute; esse caminho ainda aguarda aceite AWS. Na UAT, o Lab 16 prepara apenas as CRDs e a GatewayClass, sem criar rotas ou ALBs públicos. | **Não.** A entrada é do Hub e não dá acesso às VPCs de workload. |
| Navegador → Faturas / Ping | Publicação opcional: dois ALBs HTTPS do EKS Auto Mode nas três sub-redes públicas, com `0.0.0.0/0` no HTTPS como exceção UAT descartável. Backend HTTP na VPC até os pods privados (Faturas no PCI, Ping no Non-PCI). | **Não.** A publicação não abre as APIs EKS. |
| Operador → EKS Management UAT | API pública da exceção de lab, com sessão IAM e autorização de acesso ao cluster. | **Não.** Não cria rota privada entre contas. |
| Managed Grafana → Loki/Tempo | Workspace ligado à VPC do Hub → Resource Endpoint → PrivateLink → Resource Gateway na Spoke → ALB interno HTTPS da Gateway API → proxy autenticado → backends do Management. | **Não há roteamento entre VPCs.** Existe conectividade privada ao serviço publicado. |
| Managed Grafana → AMP | Consulta à API AWS com IAM cross-account. | **Não.** Caminho separado da consulta de logs e traces. |

O [Application Load Balancer (ALB)](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/introduction.html) roteia tráfego HTTP(S) para os serviços configurados. Na POC, o ALB público do Hub publica o Argo Workflows; o ALB interno da Spoke recebe apenas a consulta privada de telemetria. A publicação de Faturas e Ping é opcional.

### PrivateLink para a leitura de telemetria

O [AWS PrivateLink](https://docs.aws.amazon.com/vpc/latest/privatelink/privatelink-access-resources.html) permite alcançar recursos específicos de outra VPC sem conectar as duas redes por inteiro.

| Peça | O que é e como a POC usa |
| --- | --- |
| [Resource Endpoint](https://docs.aws.amazon.com/vpc/latest/privatelink/use-resource-endpoint.html) | Ponto de entrada privado na VPC consumidora. No Hub, recebe as consultas do Managed Grafana aos backends da UAT. |
| [Resource Gateway](https://docs.aws.amazon.com/vpc/latest/privatelink/resource-gateway.html) | Ponto de acesso na VPC provedora para alcançar o destino compartilhado. Na Spoke, dá acesso ao ALB interno; o ALB encerra TLS e encaminha ao proxy autenticado de leitura. |
| [Resource Configuration](https://docs.aws.amazon.com/vpc/latest/privatelink/resource-configuration.html) | Define o recurso específico a compartilhar, incluindo o destino e as portas. Na POC, descreve o endpoint de leitura do ALB interno. |
| [AWS Resource Access Manager (RAM)](https://docs.aws.amazon.com/ram/latest/userguide/what-is.html) | Compartilha recursos AWS com outras contas. A Spoke compartilha a Resource Configuration com a conta Plataforma, sem abrir acesso ao cluster inteiro. |

A solução não expõe ingestão, S3 ou API Kubernetes. Para DNS, SNI, verificações de acesso e teardown, veja o [Lab 26e](../../labs/26e-hub-private-observability.md).

A ingestão continua local ao ambiente. O [OpenTelemetry Collector](https://opentelemetry.io/docs/collector/) recebe, processa e encaminha telemetria. Na POC, os Collectors enviam métricas diretamente ao AMP e encaminham logs e traces ao OTel Gateway no Management, que também é um Collector. O [Grafana Loki](https://grafana.com/docs/loki/latest/) recebe e consulta logs; o [Grafana Tempo](https://grafana.com/docs/tempo/latest/) faz o mesmo para traces distribuídos. Ambos rodam no Management e persistem seus dados em buckets S3 separados, não como serviços gerenciados da AWS. O Grafana consulta os backends, não os buckets. A resposta da consulta cruza a fronteira de conta, mas coleta e armazenamento não são centralizados. PCI exige validação própria das fronteiras de ingestão, armazenamento e consulta.

### Origens, destinos e fronteiras

A entrada privada de consulta do Management não é a entrada pública do Hub, nem o OTel Gateway de ingestão. O Grafana consulta o AMP pelas APIs AWS, assumindo uma role de leitura da UAT. A conexão do Grafana não cria peering nem Transit Gateway e não publica a API Kubernetes ou a ingestão de telemetria da Spoke.

**Referências:** [ADR de conectividade do Argo CD](../adr/0008-managed-argocd-connectivity.md) · [ADR de observabilidade](../adr/0010-observability-topology.md) · [Fluxo e critérios de aceite](../flows/observability.md) · [AWS: EKS privado e cross-account no Argo CD](https://docs.aws.amazon.com/eks/latest/userguide/argocd-register-clusters.html)
