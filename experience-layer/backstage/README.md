# Backstage local: prévia de S3 privado

Este é o primeiro exercício opcional da [Experience Layer](../../docs/learning-roadmap.md#fase-7--experience-layer-e-developer-experience). Use-o depois de entender [domínios e responsabilidades](../../docs/experience-domains.md). Está separado da instalação dos ambientes e não muda `make all`.

## Executar

Pré-requisitos: Node.js 24 LTS (mínimo 24.15), Yarn 4.13.0 via Corepack e utilitários de compilação nativa quando a sua plataforma não tiver binário SQLite pré-compilado. A base foi gerada com [@backstage/create-app](https://backstage.io/docs/getting-started/create-an-app/) 0.9.5 (Backstage 1.58.0).

```bash
cd experience-layer/backstage
corepack yarn install --immutable
NODE_ENV=development corepack yarn start
```

Abra **http://127.0.0.1:3000**, entre como visitante e vá a **Solicitar recurso → Solicitar S3 privado (prévia)**. Escolha `contoso-bank / uat`, o domínio fictício `dados` ou `pagamentos`, a parte PCI ou Non-PCI e uma referência como `exportacoes`. Copie a proposta JSON ao final.

Para verificar pelo mesmo backend do formulário, com o portal rodando:

```bash
node scripts/smoke.mjs
```

## O que acontece com a proposta

`ObjectStorageProposal` descreve a intenção de forma neutra. O resultado tem `private: true`, `execution: preview-only` e um identificador lógico composto de entidade, ambiente, domínio, parte e referência. Não é um CRD, não tem endereço de bucket e não é sincronizado pelo Argo CD. Os domínios e times do catálogo são exemplos locais; não são permissões de usuário nem alteração nos domínios existentes.

O caminho futuro é **Backstage → PR no Git → revisão → Argo CD → IaC Stack**. A POC já tem raízes genéricas e roteamento de domínio validados offline, mas o registro de destinos autorizados está vazio. As flags na configuração indicam se a parte do domínio prevê S3 ou banco; não concedem, por si só, permissão para provisionar. Antes de enviar pedidos de verdade, é preciso cadastrar e revisar um destino com state e parâmetros Bridge separados por identidade, definir a aprovação por escopo e validar o fluxo na AWS. A stack legada de Faturas continua independente e não é adotada pela prévia. A futura publicação do PR deve usar GitHub App com escopo mínimo, não uma credencial do visitante.

## Limites do lab

Frontend e backend escutam somente em loopback. O visitante é exclusivo de desenvolvimento; o catálogo é local e o banco é temporário. A política nega por padrão e só habilita a leitura e o exercício local. Não há módulo de publicação Git, cliente Kubernetes ou conexão AWS, e o portal não é publicado na internet. Os resultados do visitante têm identidade compartilhada: não use o lab para dados reais, ambientes reais ou simulação de isolamento multiusuário.

A marca IaC Stack vem da [fonte oficial do projeto](https://github.com/iacstack/iac-stack-controller/blob/main/website/static/brand/logo.svg). O restante mantém a estrutura padrão do Backstage, com navegação curta para o exercício.

