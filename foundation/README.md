# Foundation — configuração e módulos centrais

A Foundation é de **ownership da plataforma central**. O monorepo reutiliza stacks Terraform, o módulo compartilhado [Configuration](modules/configuration/README.md) e valores [Network](config/network.yaml)/[EKS](config/eks.yaml) por Entity/Environment.

- [Padrão Terraform da POC](terraform-pattern.md): módulos, raízes, precedência de YAML e inputs da IaCStack.
- [Infraestrutura AWS: Hub, spoke e caminhos de rede](../docs/infrastructure/README.md).
- [GitOps Bridge](modules/gitops-bridge/README.md): módulo Terraform compartilhado; cada raiz seleciona os metadados e gerencia seus parâmetros SSM no próprio state.
- [Preparação de IAM, Network, EKS e ofertas opcionais](stacks/README.md) com os módulos compartilhados, perfis Hub/spoke e outputs do Bridge.
- Os registros [UAT](config/contoso-bank/uat/environment.yaml) e [PROD](config/contoso-bank/prod/environment.yaml) declaram o baseline de rede e os clusters EKS previstos. O [cadastro comum](config/common.yaml) concentra os IDs das contas, regiões, padrão de roles e configuração S3. Use o [modelo](environment.example.yaml) para novos registros. A UAT usa [IAM existente](../labs/13-uat-iam.md#pré-requisitos). PROD entra no [exercício de isolamento](../docs/learning-roadmap.md#etapa-31--isolamento-por-environment).

[← Início](../README.md) · [Arquitetura](../docs/architecture.md) · [Roadmap](../docs/learning-roadmap.md)

Os registros `environment.yaml` descrevem o destino e a topologia pretendida; as flags `core.eks*` não são as flags de provisionamento da raiz EKS. Na UAT, IAM (13) entrega roles, Network (14) monta a VPC e EKS (15) provisiona Management, Non-PCI e PCI no mesmo state de EKS. As flags `eks.clusters.nonPci` e `eks.clusters.pci` governam os destinos de workload; a Etapa 30 mede isolamento, não é a primeira implantação PCI. A mudança de uma flag de `true` para `false` em cluster já gerenciado pode propor destroy. A implementação das raízes e utilitários não implica provisionamento AWS concluído.

O exercício opcional do Simulator usa a raiz Simulator em Kubernetes. A [Etapa 01](../labs/01-platform-management-cluster.md) provisiona o Hub EKS. O primeiro Workflow de IAM na UAT confere identidade e backend antes do plan.

## Organização do Terraform

Cada diretório de `modules/` oferece uma responsabilidade reutilizável. Cada raiz em `stacks/` seleciona módulos, configura o provider e mantém seu próprio state. A composição permanece na raiz. Por exemplo, o módulo EKS recebe a rede por entradas e a raiz decide se consulta o Bridge ou usa os valores fornecidos.

| Arquivo | Responsabilidade |
| --- | --- |
| `README.md` | Objetivo, consumo e limites da unidade |
| `main.tf` | Recursos e composição principal |
| `variables.tf` e `outputs.tf` | Entradas e saídas com descrições |
| `data.tf` | Consultas externas, quando houver blocos `data` |
| `versions.tf` | Requisitos do Terraform e dos providers |
| `providers.tf` e `backend.tf` | Identidade de execução e backend da raiz |

Arquivos adicionais agrupam recursos com a mesma finalidade, como [acesso ao Management](stacks/eks/management.tf) e [rede do Gateway](stacks/observability/gateway-network.tf). A separação de arquivos dentro do diretório preserva o grafo e o state. Crie outro módulo quando houver um contrato de reutilização claro.

### Módulos reutilizáveis

- [Configuration](modules/configuration/README.md) e [GitOps Bridge](modules/gitops-bridge/README.md) tratam a leitura de YAML e a publicação de metadados no SSM.
- [Network](modules/network/README.md), [EKS](modules/eks/README.md) e [Argo CD](modules/argocd/README.md) compõem a infraestrutura de clusters.
- [ObjectStorage](modules/object-storage/README.md) e [Database](modules/database/README.md) oferecem armazenamento e banco de dados.

A estrutura segue as orientações da HashiCorp sobre [organização de módulos](https://developer.hashicorp.com/terraform/language/modules/develop/structure), [estilo HCL](https://developer.hashicorp.com/terraform/language/style) e [composição](https://developer.hashicorp.com/terraform/language/modules/develop/composition).

## Configuration

Cada stack informa a raiz de configuração, o nome base do YAML, a Entity técnica e o Environment. O campo `entities.<id-técnico>.configDirectory` em `common.yaml` mapeia somente o diretório em Git; Contoso Bank usa `contoso-bank/` sem mudar o ID técnico `entity-a`. Quando o campo não existe, usa-se o próprio ID técnico. Com `stack = "EC2"`, o módulo procura `EC2.yaml` na raiz, depois sob a Entity e, por fim, sob o Environment. Utilize a mesma capitalização do arquivo. Os níveis ausentes são ignorados.

Uma entrada como esta fica disponível em `module.configuration.values.ec2.network.cidrs`.

```yaml
ec2:
  instance_type: t3.micro
  network:
    cidrs:
      - 10.80.0.0/16
      - 10.81.0.0/16
```

Overrides em objetos preservam as chaves vizinhas. Um override de `cidrs` substitui a lista inteira. A stack EC2 pode adotar esse YAML e tipar os campos nas suas próprias variáveis. [Testes de herança](modules/configuration/tests/configuration.tftest.hcl)
