# Infraestrutura AWS da POC

[← Início](../../README.md) · [Arquitetura lógica](../architecture.md) · [Roadmap](../learning-roadmap.md)

Esta é a referência física da POC: **contas AWS, VPCs, sub-redes, clusters, roteamento e conectividade**. Os planos lógicos descrevem as responsabilidades; aqui mostramos onde os recursos ficam e por onde o tráfego passa.

A conta **Plataforma** tem o Hub. **UAT** e **PROD** são contas distintas, cada uma com sua própria VPC; UAT é a primeira spoke. Os SVGs omitem IPs, CIDRs e identificadores de conta. **Código não é implantação:** a rede UAT anterior foi exercitada e desmontada. O recorte atual termina na Spoke Foundation, sem aceite AWS registrado para a nova raiz. Clusters de workload, Capabilities e o caminho de observabilidade estão no desenho-alvo. [Estado da POC](../learning-roadmap.md#estado-da-poc)

## Conta Plataforma: Hub

![VPC do Hub em três AZs, com sub-redes de aplicação, banco e balanceadores e serviços de conta](diagrams/aws-hub.svg)

| Grupo | Sub-redes | Uso e rotas |
| :--- | :--- | :--- |
| Aplicação | 3 privadas, uma por AZ | Nós do Hub EKS Auto Mode. Saída pelo NAT Gateway regional e Internet Gateway. A rota para S3 usa um endpoint Gateway. |
| Database | 3 privadas, uma por AZ | Rede reservada, sem rota padrão de saída. A fundação do Hub não cria banco. |
| Load balancer | 3 públicas, uma por AZ | Rota direta ao Internet Gateway. Descoberta para o ALB público da interface do Argo Workflows, quando habilitada. Os nós do Hub não ficam nessas sub-redes. |

Argo Workflows e IaC Stack Controller rodam no Hub EKS. A **EKS Capability for Argo CD** é um serviço gerenciado pela AWS associado ao Hub, não um Argo CD instalado nos nós. O Hub mantém a API privada e aceita conexões públicas IPv4 (`0.0.0.0/0`) no lab descartável para simplificar o acesso com IP dinâmico. IAM e RBAC continuam ativos.

S3 e IAM são recursos da conta, não recursos alocados nas sub-redes. O bucket de state do bootstrap é separado do bucket central de state e artifacts do IaC Stack, com chaves por destino e stack. A Pod Identity da ServiceAccount fornece a identidade de origem do executor para S3 e STS. O Managed Grafana e sua conexão à VPC da Plataforma fazem parte da topologia-alvo.

**Código:** [Bootstrap do Hub](../../foundation/stacks/platform-hub/main.tf) · [Sub-redes públicas](../../foundation/modules/network/hub-public-lb.tf) · [Identidade e backend do executor](../../foundation/iam/executor/README.md)

## Conta da spoke: UAT

![VPC UAT com doze sub-redes privadas distribuídas em três AZs, EKS Management e dois clusters de workload previstos](diagrams/aws-spoke.svg)

A **Spoke Foundation** prepara uma VPC com quatro grupos de três sub-redes privadas, uma por AZ, e cria **somente o EKS Management**.

| Grupo privado | Destino | Recorte atual |
| :--- | :--- | :--- |
| Management | EKS Auto Mode de gestão | Cluster criado pela Foundation. Argo CD local, ESO e observabilidade entram depois. |
| Non-PCI | EKS de workloads Non-PCI | Só a rede entra agora; o cluster terá stack própria de workloads. |
| PCI | EKS de workloads PCI | Só a rede entra agora; o cluster e a prova de isolamento são posteriores. |
| Database | Banco gerenciado, como Aurora PostgreSQL | Só a rede entra agora. O banco é uma entrega futura, prevista via módulo Terraform e IaC Stack. |

No perfil atual, o NAT Gateway **zonal** usa uma sub-rede pública adicional de egress na primeira AZ. Ela **não** entra na conta das doze privadas. Management, Non-PCI e PCI têm saída via NAT e rota ao endpoint Gateway do S3. Database mantém rotas locais, sem rota padrão de saída. A separação em sub-redes organiza o placement, mas não comprova isolamento PCI: rotas, security groups e autorizações devem ser testados.

O Management mantém a API privada e habilita **API pública IPv4 acessível de qualquer origem no lab descartável de UAT**. IAM, Access Entry e RBAC continuam exigidos. Esse acesso público é do operador; não é uma dependência do Argo CD gerenciado e não se estende ao Hub, a PROD ou aos clusters de workload.

A Foundation publica no Parameter Store da UAT o ID da VPC, quatro listas de sub-redes, nome e endpoint do Management. Não publica state, credenciais ou kubeconfig. O Management consome a rede diretamente no grafo Terraform; as stacks seguintes podem ler os metadados por SSM. As roles que autorizam o executor na UAT já existem e ficam fora da montagem e desmontagem deste ciclo.

**Código:** [Spoke Foundation](../../foundation/stacks/spoke-foundation/main.tf) · [EKS Management](../../foundation/stacks/spoke-foundation/spoke-foundation.tf) · [Sub-redes e rotas](../../foundation/modules/network/main.tf) · [Raiz EKS de workloads](../../foundation/stacks/eks/main.tf)

## Caminhos de rede e de acesso

![GitOps pela conectividade gerenciada AWS, consulta via PrivateLink e execução Terraform pelas APIs AWS](diagrams/aws-conectividade.svg)

| Origem → destino | Caminho e autorização | Precisa de rota entre VPCs? |
| :--- | :--- | :--- |
| Argo CD gerenciado → API do EKS UAT | Registro por **ARN**, Access Entry para a role da Capability e RBAC com escopo no destino. A AWS fornece o transporte gerenciado. | **Não.** Esse transporte não atende Pods, acesso humano nem telemetria. |
| Argo CD local → EKS Non-PCI/PCI | HTTPS à API privada na própria spoke. Autorizar a origem no security group do destino e a identidade no cluster; testar cada destino. | **Não.** Precisa de acesso **dentro** da VPC da spoke. |
| Executor no Hub → APIs AWS da UAT | Pod Identity → STS → cadeia de roles da UAT → APIs regionais de EC2, EKS e SSM. | **Não.** Precisa alcançar as APIs AWS, não a API Kubernetes do cluster de destino. |
| Operador → EKS Management UAT | API pública da exceção de lab, com sessão IAM e autorização de acesso ao cluster. | **Não.** Não cria rota privada entre contas. |
| Managed Grafana → Loki/Tempo | Workspace ligado à VPC do Hub → interface endpoint → PrivateLink → endpoint service e NLB interno na spoke → proxy HTTPS autenticado → backends do Management. | **Não há roteamento entre VPCs.** Existe conectividade privada ao serviço publicado. |
| Managed Grafana → AMP | Consulta à API AWS com IAM cross-account. | **Não.** Caminho separado da consulta de logs e traces. |

### PrivateLink para a leitura de telemetria

A conta Plataforma é a consumidora do endpoint. A spoke publica só as rotas autorizadas de leitura: o Grafana inicia a conexão HTTPS e recebe as respostas pelo mesmo caminho. O NLB entrega ao proxy, que autentica o workspace e limita as rotas e o escopo de consulta. O serviço não expõe ingestão, acesso direto ao S3 ou API Kubernetes. No aceite, conferir DNS e TLS, acesso a partir do workspace, autorização na fonte e negação de chamadas sem credencial ou de escrita. O placement dos endpoints/NLB e seus controles de rede são parte dessa etapa posterior, não novos grupos na Foundation.

A ingestão continua local ao ambiente. Os Collectors enviam métricas diretamente ao **AMP**. Logs e traces vão ao **OTel Gateway no Management**, seguem ao **Loki e Tempo** e persistem no **S3 daquele ambiente**. O Grafana consulta os backends, não os buckets. A resposta da consulta cruza a fronteira de conta, mas coleta e armazenamento não são centralizados. PCI exige validação própria das fronteiras de ingestão, armazenamento e consulta.

**Referências:** [ADR de conectividade do Argo CD](../adr/0008-managed-argocd-connectivity.md) · [ADR de observabilidade](../adr/0010-observability-topology.md) · [Fluxo e critérios de aceite](../flows/observability.md) · [AWS: EKS privado e cross-account no Argo CD](https://docs.aws.amazon.com/eks/latest/userguide/argocd-register-clusters.html) · [AWS: Managed Grafana em VPC](https://docs.aws.amazon.com/grafana/latest/userguide/AMG-configure-vpc.html) · [AWS: endpoint service do PrivateLink](https://docs.aws.amazon.com/vpc/latest/privatelink/create-endpoint-service.html)
