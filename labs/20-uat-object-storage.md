# Etapa 20 — ObjectStorage de Cartões e Faturas

## Objetivo

Provisionar na UAT um bucket S3 privado, onde a aplicação Cartões e Faturas gravará os PDFs gerados no fechamento. Esta etapa não instala a aplicação nem associa uma role a seu Pod.

## O que será feito

O Argo CD do Hub sincroniza a [intenção ObjectStorage](../data-plane/entity-a/domains/cartoes-faturas/uat/infrastructure/object-storage/stack.yaml). O IaCStack executa o plan na UAT, o OPA verifica os limites da oferta e o apply aguarda aprovação humana. Use uma revisão publicada que contenha a intenção, seu perfil de execução e as políticas correspondentes. Conclua primeiro a [Etapa 17](17-uat-bridge.md), pois o consumo usa o mesmo SecretStore. Confira conta, região e custos antes do apply.

- `uat_connect` confere o contexto da UAT. Os waits iniciais confirmam a prontidão da stack de EKS e do ESO no Management.
- `uat_application` registra a aplicação GitOps no Hub, e `uat_wait` espera a infraestrutura. Na UI do Argo Workflows, revise plano, conta, região e revisão; aprove apenas se houver o bucket previsto, seus controles e os dois parâmetros SSM.
- Depois do apply, o Argo CD sincroniza o ExternalSecret do bucket. `uat_wait_bridge` verifica o SecretStore e o consumo sem imprimir valores de Secrets.

<!-- make:up -->
```bash
source labs/uat.sh
uat_connect 20
uat_ready entity-a-uat-eks
hub -n argocd wait application/uat-eso --for=jsonpath='{.status.health.status}'=Healthy --timeout=5m
uat_application entity-a-uat-object-storage
uat_wait entity-a-uat-object-storage
uat_application uat-cartoes-storage-bridge
uat_wait_bridge cartoes-storage
```

## Por que fizemos assim

O [módulo ObjectStorage](../foundation/modules/object-storage/main.tf) serve para o caso comum de armazenamento privado. Bloqueia acesso público, desabilita ACLs, usa SSE-S3 e exige TLS. A [raiz da stack](../foundation/stacks/object-storage/README.md) define o nome do bucket a partir de entidade, ambiente e conta e só publica nome e região. A role de Pod Identity da aplicação, a associação ao ServiceAccount e a configuração `S3_BUCKET` e `AWS_REGION` entram no CD. Nenhuma permissão de S3 é atribuída às roles de nodes do EKS nesta etapa.

## Resultado esperado

A stack fica `Ready` após o apply aprovado. O bucket vazio existe na conta UAT, e o Bridge publica `bucket-name` e `region` em `/platform/entity-a/uat/object-storage/`. O ExternalSecret `cartoes-storage` no Management fica `Ready`; o CD pode consumir os metadados sem ler o state Terraform. O próximo passo da trilha de capacidades é o Aurora PostgreSQL.

Para conferir o resultado, depois de verificar o prefixo e a conta da UAT, leia os dois parâmetros e consulte o bloqueio de acesso público do bucket. As consultas não criam objetos nem escrevem em S3:

```bash
bucket="$(uat ssm get-parameter --name /platform/entity-a/uat/object-storage/bucket-name --query 'Parameter.Value' --output text)"
uat ssm get-parameter --name /platform/entity-a/uat/object-storage/region --query 'Parameter.Value' --output text
uat s3api get-public-access-block --bucket "$bucket"
```

## Desmontagem

Remova o consumo pelo GitOps após verificar as dependências. Revise o conteúdo e solicite um destroy explícito da stack pelo GitOps, com o mesmo state e aprovação. Se o bucket contiver PDFs, o destroy não os apagará automaticamente. Trate os objetos separadamente, de acordo com a autorização do lab, e só então aprove a remoção. Se o CD da aplicação já estiver ativo, interrompa o uso do bucket antes de desmontá-lo.
