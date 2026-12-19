# Terraform na POC: módulos, configuração e execução

[← Foundation](README.md) · [Raízes Terraform e backends](stacks/README.md) · [Fluxo IaC Stack](../docs/flows/iacstack.md)

A POC separa **como construir** um recurso no Terraform, **onde e com quais parâmetros** ele deve existir no YAML e **com qual identidade** o workflow pode executar. Um pedido não carrega credenciais nem escolhe onde gravar o state.

## Módulo, raiz e instância

| Unidade | O que contém | Exemplo |
| --- | --- | --- |
| Módulo em `foundation/modules/` | Recursos reutilizáveis com entradas e saídas. Não tem state independente quando é chamado por uma raiz. | [Object Storage](modules/object-storage/README.md) configura o bucket privado; [GitOps Bridge](modules/gitops-bridge/README.md) publica os parâmetros que a raiz escolhe. |
| Raiz em `foundation/stacks/` | Ponto de execução do Terraform: combina módulos, configura provider e backend e define entradas e outputs. Os arquivos `.tf` de uma mesma pasta compõem o mesmo grafo. | [Object Storage legado](stacks/object-storage/main.tf) monta o bucket de Faturas e publica nome e região. [Domain Object Storage](stacks/domain-object-storage/main.tf) compõe os mesmos módulos com identidade e flags de domínio. |
| Instância de uma raiz | Conjunto concreto de valores, conta, região e chave de state. O mesmo código pode atender instâncias diferentes sem compartilhar state. | Na Spoke, IAM, Network e EKS são raízes separadas. A raiz EKS recebe a rede e as roles como entradas ou as consulta pelo Bridge; não monta a VPC outra vez. |
| Intenção no Data Plane | Manifesto `IaCStack`: pede uma instância autorizada. Não é um módulo Terraform nem um arquivo `tfvars`. | [Intenção S3 de Faturas](../data-plane/contoso-bank/domains/faturas/uat/infrastructure/object-storage/stack.yaml). |

O bootstrap do [Hub](stacks/platform-hub/README.md) é a exceção operacional: começa no terminal, com backend S3 próprio e opções locais de bootstrap. Não segue a matriz de inputs do workflow da Spoke e não usa seu bucket de state.

## Onde fica a configuração e quem prevalece

| Camada | Arquivo | Papel |
| --- | --- | --- |
| Cadastro comum | [`config/common.yaml`](config/common.yaml) | Registro confiável: usa `contoso-bank` como ID único do cadastro e diretório, associa ambientes a contas, regiões e namespaces e define convenções de roles e backend. Não funciona como primeira camada de um merge genérico de Network/EKS. |
| Baseline e overrides do componente | [`config/network.yaml`](config/network.yaml), [`config/eks.yaml`](config/eks.yaml); opcionalmente `config/<entidade>/<componente>.yaml`; por fim `config/<entidade>/<ambiente>/<componente>.yaml` | O módulo [Configuration](modules/configuration/README.md) lê, para o componente solicitado, global → entidade → ambiente. Arquivos ausentes são ignorados; mapas são mesclados recursivamente, listas e escalares são substituídos. Exemplo: [override Network UAT](config/contoso-bank/uat/network.yaml). |
| Registro da Spoke | [`config/contoso-bank/uat/environment.yaml`](config/contoso-bank/uat/environment.yaml) | Declara identidade e topologia da UAT, com `core.eksManagement`, `core.eksPci` e `core.eksNonPci`. Essas flags não são um override do `eks.yaml`. Para a oferta genérica, Management precisa estar habilitado e as duas flags de workload devem concordar com `eks.clusters.pci` e `eks.clusters.nonPci` efetivos. |
| Oferta de domínio | [`config/contoso-bank/uat/domains/faturas.yaml`](config/contoso-bank/uat/domains/faturas.yaml) | Booleans `objectStorage.{pci,nonPci}` e `database.{pci,nonPci}`. Os dois mapas e as duas chaves em cada mapa são explícitos. Não há fallback para o outro ambiente ou parte; uma oferta só pode ser habilitada em parte existente. |
| Identidade e ownership do domínio | [`data-plane/contoso-bank/domains/faturas/domain.yaml`](../data-plane/contoso-bank/domains/faturas/domain.yaml) | Registra domínio, entidade lógica, ambientes e time dono. `parts` é opcional para o preview; se omitido, entram as partes habilitadas no baseline. Dono e identidade não são repetidos no arquivo de flags. |

Dentro de uma raiz, a precedência de uma variável opcional sobre os valores YAML ou SSM depende do HCL. Por exemplo, [Network](stacks/network/main.tf) usa `azs` explícita se não for `null`, senão usa o YAML efetivo. [EKS](stacks/eks/main.tf) usa a VPC, sub-redes e roles informadas quando presentes, senão consulta os registros da rede e do IAM no SSM. São opções da **raiz**, não campos livres em `spec.inputs`. A raiz legada de S3 não lê `domains/faturas.yaml`; configura o nome e o prefixo históricos diretamente.

## O que entra em uma IaCStack e o que o Terraform recebe

A identidade do CR vem de `metadata.name` e `metadata.namespace`. Declare `spec.sourceRef.repository` e `spec.sourceRef.path`; a versão é opcional (default `latest`). `spec.workflowRef.name` é um alias opcional de uma integração cadastrada, e sua ausência seleciona a integração padrão. `dependsOn`, reconciliação, suspensão e lifecycle são controles do CR, não entradas Terraform. O controller encaminha o mapa de strings `spec.inputs`; é o workflow que exige as chaves e valida seus valores. Veja o [contrato de execução](../docs/flows/iacstack-execution-contract.md).

| Fluxo | `spec.inputs` aceitos, exatamente | Entradas efetivas da raiz |
| --- | --- | --- |
| Spoke UAT legada | `entity: contoso-bank`, `environment: uat`. Nome, namespace, origem e política devem coincidir com [o perfil](../workflow-plane/argo-workflows/iacstack/aws-spoke.json). | `entity: contoso-bank`, `environment: uat`, `region`, `account_id` e `execution_role_arn` derivadas. EKS recebe também `argocd_role_arn` do Hub; defaults e consultas estão no `variables.tf` e no HCL de cada raiz. |
| Domínio genérico, opt-in | As cinco strings `entity`, `environment`, `domain`, `part` (`pci` ou `non-pci`) e `reference` (por exemplo, `default`). Igualdade exata com o slot aprovado; campos a mais são rejeitados. | Identidade da entidade, ambiente, domínio, parte, referência, região, conta e ARN da role dedicada. O tipo `object-storage` ou `database` vem do slot/raiz autorizados; não entra no mapa como chave extra. |
| [Simulator](../control-plane/iacstack/examples/simulator/stacks.yaml) | `entity: contoso-bank`, `environment: simulator`. | `slot` e `namespace` derivados do perfil e `config_root` do checkout. O destino do provider é Kubernetes, não a AWS da Spoke. |
| [Demo EC2](../control-plane/iacstack/examples/demo-ec2/base/stack.yaml) | `entity: platform`, `environment: hub`. | `region`, `account_id`, `execution_role_arn` e `vpc_id`, `subnet_id`, `ami_id` do perfil preparado. A revisão da demo também precisa coincidir com o perfil. |

Nas raízes AWS da Spoke, as quatro variáveis comuns sem default no HCL são `entity`, `environment`, `region` e `account_id`. As genéricas acrescentam `domain`, `part` e `reference`. `execution_role_arn` e `execution_profile` têm default `null` no HCL, mas a pipeline fornece a role e exporta o perfil de execução temporário; isso **não** torna IAM opcional. A própria raiz EKS exige `argocd_role_arn`. Conta, região, política, credenciais, bucket/chave de backend e parâmetros de rede não são overrides livres no pedido.

O [resolver e executor](../workflow-plane/argo-workflows/iacstack/pipeline.sh) validam o pedido contra o perfil, fixam a revisão e escrevem o JSON temporário `variables.tfvars.json` a partir do contexto resolvido. No legado, `latest` na origem GitOps usa a anotação de revisão quando ela existe e é um SHA completo (senão, `HEAD`); a demo tem fixação própria. No genérico, `latest` ou a versão explícita só podem resultar no `sourceRevision` aprovado no slot. As flags são lidas **nesse mesmo SHA**, antes de assumir a role ou acessar o backend.

## Exemplo offline: de Faturas ao state e ao Bridge

Na raiz do repositório, execute a prévia com o cadastro real, sem provisionar:

```sh
make domain-plan DOMAIN_CONFIG=data-plane/contoso-bank/domains/faturas/domain.yaml ENVIRONMENT=uat
```

Na revisão atual, a saída é `DomainPlanPreview` com `execution: preview-only`, owner `team-faturas` e as duas partes. A proposta S3 da parte PCI tem referência `default` e `private: true`. Não é um `IaCStack`, não deve ser sincronizada pelo Argo e não é um `terraform plan`.

- **Se essa proposta se tornasse um pedido genérico autorizado:** o slot seria `contoso-bank--uat--faturas--pci--object-storage--default`, no namespace `contoso-bank-uat`, com a raiz [Domain Object Storage](stacks/domain-object-storage/main.tf). O executor derivaria a chave `backend/contoso-bank/uat/domains/faturas/pci/object-storage/default/terraform.tfstate`. Após um apply, a raiz publicaria `bucket-name` e `region` sob `/platform/contoso-bank/uat/domains/faturas/pci/object-storage/default` no Parameter Store. O [registro genérico](../workflow-plane/argo-workflows/iacstack/domain-routing.md) está vazio: esses são destinos calculados, não um slot ou recurso ativo.
- **O que o Lab 20 usa hoje:** o manifesto [`contoso-bank-uat-object-storage`](../data-plane/contoso-bank/domains/faturas/uat/infrastructure/object-storage/stack.yaml) aponta para a raiz legada. Argo CD sincroniza o CR no Hub; o Controller agenda o workflow; o workflow autoriza a origem e o destino e executa o Terraform. A chave é `backend/contoso-bank/uat/object-storage/terraform.tfstate` e o prefixo Bridge é `/platform/contoso-bank/uat/faturas-s3`. A prévia não adota o bucket nem migra a chave. Use a nomenclatura da revisão atual numa instalação limpa; qualquer adoção ou migração de state anterior exige avaliação separada.

O backend S3 do executor fica na conta Plataforma, com criptografia, locking nativo do S3 e um marcador `.binding` próprio da chave. O workflow rejeita state preexistente sem o vínculo esperado ou com destino divergente. O bucket de state **não** é o bucket da aplicação. O Bridge publica apenas metadados selecionados; state, planos e credenciais ficam fora do Git e fora do Bridge. [Detalhes do backend](stacks/README.md) · [Consumo do Bridge](../docs/flows/gitops-bridge.md)

**Mudança de flag não é pedido de destroy.** No preview, `false` omite a oferta; no genérico, bloqueia execuções para a oferta/parte naquele SHA. A retirada real exige drenar disparos e, se for para apagar a infraestrutura, usar a operação explícita, o mesmo state e o plano aprovado antes de retirar a elegibilidade. Um slot preso a SHA anterior não muda só porque o YAML na branch mudou. Separadamente, desabilitar um recurso contado na raiz EKS pode fazer um plano da raiz propor destroy; revise esse plano. Não trate o aceite AWS dos slots genéricos como concluído.

## Referências

- Kief Morris, [*Infrastructure as Code*, 2ª ed., cap. 7: Configuring Stack Instances](https://www.oreilly.com/library/view/infrastructure-as-code/9781098114664/ch07.html), seção *Pattern: Stack Configuration Files*: separar a configuração das instâncias do código que define a stack.
- Thoughtworks, [configuração parcial de backend com Terraform](https://www.thoughtworks.com/en-us/insights/blog/devops/how-Terraform-partial-backend-configuration-enables-infrastructure-automation-at-scale): exemplo de módulos, raízes, YAML de ambiente centralizado e backend independente.
- HashiCorp: [variáveis de entrada](https://developer.hashicorp.com/terraform/language/values/variables), [`yamldecode`](https://developer.hashicorp.com/terraform/language/functions/yamldecode) e [backend S3](https://developer.hashicorp.com/terraform/language/backend/s3).
- Adam Wiggins, [*The Twelve-Factor App*, fator III: Config](https://www.12factor.net/config), recomenda variáveis de ambiente para configuração da **aplicação em runtime**. Aqui, o princípio de separar código e configuração é adaptado para YAML versionado **sem segredos**, fora do HCL. Não é uma exigência de que Terraform consuma variáveis de ambiente ou grave segredos em Git.
