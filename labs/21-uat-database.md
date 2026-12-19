# Etapa 21 — Aurora PostgreSQL da aplicação

[← S3](20-uat-object-storage.md) · [Roteiro](../docs/learning-roadmap.md)

## Objetivo

Provisionar um Aurora PostgreSQL privado para a aplicação fictícia Cartões e Faturas. O Aurora guarda compras e fechamentos; o S3 da etapa anterior guarda os PDFs. O deploy da aplicação e sua identidade de acesso ficam para depois.

## O que será feito

O Argo CD central sincroniza a intenção de Database no Hub. O IaC Stack executa Terraform na conta UAT com state próprio e aprovação humana. A [intenção](../data-plane/contoso-bank/domains/faturas/uat/infrastructure/database/stack.yaml) aponta para uma raiz que lê a VPC e as sub-redes publicadas pela stack Network. Um único writer `db.t3.medium` roda nas sub-redes privadas de banco. O Security Group aceita PostgreSQL apenas dos CIDRs PCI daquele ambiente.

**Esta etapa tem custo.** Verifique a tarifa provisionada do writer, do armazenamento, do I/O e do Secrets Manager antes de aprovar. O tamanho pedido não muda automaticamente para uma classe mais cara. A [matriz da AWS](https://docs.aws.amazon.com/AmazonRDS/latest/AuroraUserGuide/Concepts.DBInstanceClass.SupportAurora.html) inclui `db.t3.medium` para Aurora PostgreSQL 17.4 ou superior. Na conta/região de destino, confirme se Aurora PostgreSQL 17.11 com `db.t3.medium` está disponível; se não estiver, não aprove o plano até revisar a combinação.

## Subir o banco

Conclua a [Etapa 17](17-uat-bridge.md) para possuir um SecretStore do ESO pronto no EKS Management. O Aurora não precisa que o ESO esteja ativo para ser criado, mas o consumo dos metadados do Bridge precisa dele.

- `uat_connect` verifica conta, região e revisão Git. `uat_ready` exige a rede pronta antes de tentar ler seus parâmetros.
- `uat_application` entrega a intenção. Enquanto `uat_wait` aguarda, confira na UI do Argo Workflows a combinação de engine e classe, o writer privado, os CIDRs, a criptografia, a senha gerenciada e os cinco parâmetros esperados. O OPA deve exigir aprovação. Se o plano estiver correto e autorizado, selecione **Resume** e **Approve** na etapa de aprovação.

- Após a stack ficar pronta, a Application separada do Bridge sincroniza o ExternalSecret de Database. O wait aguarda a condição de prontidão do ESO.

<!-- make:up -->
```bash
source labs/uat.sh
uat_connect 21
uat_ready contoso-bank-uat-network
uat_application contoso-bank-uat-database
uat_wait contoso-bank-uat-database
uat_application uat-faturas-database-bridge
uat_wait_bridge faturas-database
```

## Resultado esperado

A stack fica `Ready`, com um writer privado e o endpoint de escrita do Aurora. O Bridge publica `host`, `port`, `database`  `region` e o ARN não secreto `credentials-secret-arn` sob `/platform/contoso-bank/uat/faturas-database/`. O ESO sincroniza esses metadados no EKS Management. A senha administrativa é gerenciada pelo Aurora no Secrets Manager, não entra no SSM e não deve ser copiada para Git, logs ou manifests.

### Conferência manual

Consulte a oferta regional de instância antes de aprovar e, após a aprovação, confira o estado do writer e os **nomes** publicados pelo Bridge. Os comandos abaixo são leituras; não inicializam a aplicação nem leem a senha.

```bash
source labs/uat.sh
uat_connect 21
uat rds describe-orderable-db-instance-options \
  --engine aurora-postgresql --engine-version 17.11 \
  --db-instance-class db.t3.medium --query 'OrderableDBInstanceOptions[].DBInstanceClass'
uat rds describe-db-instances --db-instance-identifier contoso-bank-uat-cartoes-faturas-writer \
  --query 'DBInstances[0].{Estado:DBInstanceStatus,Classe:DBInstanceClass,Publico:PubliclyAccessible}'
uat ssm describe-parameters \
  --parameter-filters 'Key=Path,Option=Recursive,Values=/platform/contoso-bank/uat/faturas-database/' \
  --query 'Parameters[].Name'
```

A aplicação do [Lab 22](22-uat-faturas.md) usa TLS com validação de CA e hostname. No recorte descartável, a Pod Identity permite ler apenas o secret administrativo gerenciado pelo Aurora; o usuário dedicado de aplicação fica para uma evolução. Este lab sincroniza só metadados: não instala a aplicação, não injeta credenciais no deploy e não abre acesso entre contas.

## Desmontagem

Remova primeiro consumidores da aplicação, se existirem; depois solicite destroy explícito da stack Database pelo GitOps, revise o plano e aprove no Argo Workflows. Desmonte a rede somente após o Aurora e suas dependências desaparecerem. A configuração descartável **não guarda snapshot final**. Não aprove destroy se precisar conservar os dados. A remoção do YAML ou do state não substitui destroy.
