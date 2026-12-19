# Composição de configurações YAML

Lê os arquivos existentes em três níveis, na ordem global, entidade e ambiente. Objetos são combinados recursivamente. Para listas e escalares prevalece o último valor informado. A capitalização de `stack` precisa coincidir com o nome do arquivo.

## Exemplo de uso

Na [raiz Network](../../stacks/network/main.tf), a configuração da UAT pode ser consultada com esta chamada.

```hcl
module "configuration" {
  source      = "../../modules/configuration"
  config_root = abspath("${path.module}/../../config")
  stack       = "network"
  entity      = "entity-a"
  environment = "uat"
}
```

A entrada `entity` continua sendo o ID técnico. O cadastro `common.yaml` pode mapear esse ID para um `configDirectory`: `entity-a` lê os arquivos em `contoso-bank/`. Sem o campo, o próprio ID seleciona o diretório. Nenhum desses lookups altera nomes AWS, Bridge ou state.

Consulte `module.configuration.values.network` para obter a configuração final e `module.configuration.source_paths` para conferir a precedência. O módulo usa o provider `isometry/deepmerge` e só lê arquivos locais. Mantenha segredos fora desses YAMLs.

[Implementação](main.tf) · [Entradas](variables.tf) · [Saídas](outputs.tf) · [Versões](versions.tf) · [Testes](tests/configuration.tftest.hcl)
