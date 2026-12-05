# Instalar e validar uma candidata do IaC Stack no Hub

Sem parâmetro, `make up` ou `make all` instala a release oficial fixada e
compatível com esta revisão da POC (hoje, **alpha.2**, via GHCR e Argo CD).
O modo `ECR=1 VERSION=vX.Y.Z-alpha.N` testa uma candidata no ECR privado.
Não troca uma instalação oficial existente e não atualiza automaticamente
a pinagem da POC pra uma release ainda não validada aqui.

## 1. Preparar os pacotes no ECR privado

Use AWS CLI com o profile `platform-hub` autenticado. Para staging, instale
ORAS 1.2.3; para construir o bundle localmente também são necessários
Docker/Buildx, Helm, Git, curl e jq. Não use credenciais de produção.

Se você baixou o bundle publicado como artefato do pipeline de empacotamento:

```bash
make stage-iacstack-ecr ECR=1 VERSION=v0.1.0-alpha.3 \
  IACSTACK_BUNDLE=/caminho/para/release-candidate-bundle
```

Para a candidata alpha.3 sem bundle prévio, use um checkout separado, limpo
e fixado no commit que você vai validar. Um exemplo com a candidata
documentada; confira o SHA antes de iniciar:

```bash
git clone https://github.com/iacstack/iac-stack-controller.git ../iac-stack-candidate
git -C ../iac-stack-candidate checkout --detach b8bacb9946bbd9a19b47eb727b0ce62a085e5a97

make stage-iacstack-ecr ECR=1 VERSION=v0.1.0-alpha.3 \
  IACSTACK_SOURCE=../iac-stack-candidate \
  SOURCE_SHA=b8bacb9946bbd9a19b47eb727b0ce62a085e5a97
```

O modo local chama o empacotador do produto, fixado numa revisão publicada,
mas compila o **checkout candidato**. O diretório do bundle é mostrado
antes de compilar (ou pode ser escolhido com `IACSTACK_OUTPUT`). Se o push
parar depois de empacotar, repita com `IACSTACK_BUNDLE` apontando pro mesmo
diretório, sem gerar novas imagens para a mesma versão. O staging verifica
conta/região, versões e digests, e só cria repositórios ECR privados e
imutáveis se não existirem. Não sobrescreve tags nem publica no GHCR.
O chart é copiado por último, só após as três imagens.

## 2. Subir uma vez

Com um Hub limpo:

```bash
make up ECR=1 VERSION=v0.1.0-alpha.3
# Para o aceite do Simulator sem adicionar Crossplane:
# make up-acceptance ECR=1 VERSION=v0.1.0-alpha.3
```

Passando as flags separadamente em `make up-04`, `make up-05`, `make up-06`,
ou `make status`, continue usando a mesma versão. A etapa 03 conserva a
[URL HTTPS do Argo](03-argo-workflows.md#4-acessar-a-interface-web).
A etapa 04 aplica as duas CRDs vindas do chart privado. A 05 confere o digest,
instala o chart pelo Helm e fixa a imagem do controller no digest da candidata.
A pipeline da POC continua no Argo CD. Seu executor é derivado das duas imagens
candidatas fixadas por digest porque a POC acrescenta AWS CLI, kubectl e Python.
Esse aceite comprova a integração da POC e os pacotes de controller/chart
candidatos, não que o runner original sem as extensões tenha sido usado no
Simulator. O modo ECR não grava token no cluster nem altera a API do EKS.

## 3. Aceite e limpeza

Abra a URL do Argo do Lab 03; confira o certificado conforme o guia
antes de usar o token. Registre o SHA e digests do bundle e os workflows de
[aceite do Simulator no Lab 06](06-iacstack-simulator.md). Confira grafo,
logs, artefato do plano, aprovação quando prevista, resultado do apply
e o estado no Kubernetes. Não confunda esse ensaio com publicação oficial.

Siga o [teardown em ordem inversa](../control-plane/iacstack/teardown.md),
incluindo o Helm da candidata e as duas CRDs. O teardown do Lab 03 remove
o NLB. Repositórios privados do ECR e buckets de state permanecem para
reuso; não há remoção automática de pacote.
