# ☁️ Data Plane

O Data Plane é composto de **Entities**, com Environments UAT/PROD e duas áreas de infraestrutura: **Core Infrastructure** (compartilhada) e **Domains** de negócio/aplicação. Ambos pertencem ao Data Plane.

**Environment é a conta AWS inteira**, não sinônimo de Core. A divisão padrão de ownership é **Foundation → Entity Core Infrastructure → Domain Infrastructure → Domain Applications**. Uma Entity pode ter diversos Domains; cada Domain é identidade única que possui Capabilities e aplicações em UAT e/ou PROD.

## Management EKS e AWS Runtime (topologia-alvo)

Em cada conta UAT/PROD, a topologia prevê **Management EKS**, **EKS PCI** e **EKS Non-PCI**. O Management EKS hospeda o **Argo CD local**, Operators a escolher e os backends de logs e traces do ambiente. Cada cluster coleta sua própria telemetria e envia métricas direto ao **AMP da conta**. Logs e traces seguem ao Gateway do Management EKS e são armazenados por Loki/Tempo no S3 da conta. O perfil de telemetria de PCI depende da validação de isolamento. [Fluxo de observabilidade](../docs/flows/observability.md)

O **AWS Runtime** engloba Core Infrastructure (recursos compartilhados) e Domain Infrastructure (recursos de cada domínio). **Terraform**, orquestrado pelo **IaC Stack central** após o bootstrap do Hub, cria Foundation e Entity Core, como rede, dependências e EKS. As primeiras ofertas de Domain Infrastructure (S3 e Aurora) entram no `make all` nesse mesmo fluxo, com permissões e state segregados. Cada recurso externo tem um único responsável pelo seu lifecycle.

**Domain Applications:** o código e o GitHub Actions de Faturas ficam no repo da aplicação. No Lab 22, o Argo CD do Management lê os charts e valores Helm deste monorepo e entrega Faturas no PCI e Ping no Non-PCI. A revisão Git da Application fixa o estado desejado; o Hub não aplica esses workloads diretamente. No modelo-alvo, o **Application Team** é também owner dos manifests de entrega.

## Personas e consumo da infraestrutura

- **Platform Team:** responsável pelos mecanismos da plataforma, contratos, Foundation e Entity Core (inclusive EKS compartilhado), aprovações/guardrails e Golden Paths.
- **Federated DevOps Team:** ponte entre plataforma e squad; responsável por propor e gerenciar Capabilities de **Domain Infrastructure** (Database, ObjectStorage, Messaging e upgrades) via manifests no monorepo.
- **Application Team:** código e ciclo de **Domain Applications** num repositório próprio; consome Golden Paths/Starter Kits sem precisar conhecer os motores internos.

**Aplicação de demonstração.** No Lab 22, o Argo CD local renderiza os charts Helm e reconcilia Ping no Non-PCI e Faturas no PCI. Nas Etapas 22 a 25, a squad prepara o CD de **Cartões e Faturas**, do banco digital fictício. O app e seu CI com GHCR já existem no repositório separado. Compras simuladas e faturas fechadas ficam no Aurora PostgreSQL; os PDFs ficam em um bucket privado S3. O Golden Path reutiliza essa aplicação nas Etapas 34 e 35 com a solicitação federada de Capabilities, CI em GitHub Actions, Argo CD local e telemetria. [ADR-0007](../docs/adr/0007-personas-and-developer-experience.md)

## Organização atual e extensão planejada

```text
data-plane/
└── contoso-bank/
    ├── core-infrastructure/
    │   ├── uat/                 # ativo na trilha
    │   │   ├── iam/               # roles de runtime
    │   │   ├── network/           # VPC e sub-redes
    │   │   └── eks/               # Management, PCI e Non-PCI
    │   └── prod/                 # planejado
    └── domains/                  # ofertas de Cartões e Faturas em UAT
        └── faturas/
            ├── uat/
            │   └── infrastructure/      # object-storage e database
            └── prod/                    # planejado
```

O repositório da aplicação, **separado deste monorepo**, concentrará `src/`, `tests/`, `Dockerfile`, `.github/workflows/` e `k8s/` (base/overlays UAT e PROD), sob gestão do Application Team.

As [intenções ativas da UAT](contoso-bank/core-infrastructure/uat/README.md) já ficam sob a Entity. As pastas antigas [UAT](uat/README.md) e [PROD](prod/README.md) são marcadores documentais, sem manifests ativos. O cadastro de destinos e os valores Terraform ficam em [Foundation](../foundation/README.md).

Três clusters EKS por Environment na arquitetura-alvo: Management EKS com Argo CD local, EKS PCI e EKS Non-PCI; Auto Mode é preferência sob validação de custo/segurança.

[← Início](../README.md) · [Arquitetura](../docs/architecture.md) · [Estrutura](../docs/repository-structure.md)

**Contoso Bank:** a pasta `contoso-bank/` reúne os arquivos da entidade. O ID técnico `entity-a` permanece nos nomes AWS, no state e no SSM. As intenções da UAT declaram o identificador lógico `contoso-bank`; seus CRs ficam no namespace `contoso-bank-uat` do Hub. Isso não muda os namespaces de workload nas Spokes.
