# Bucket S3 privado

Recebe `bucket_name` e devolve o nome do bucket criado. O módulo bloqueia acesso público, desabilita ACLs, configura SSE-S3 e nega transporte sem TLS. As permissões de acesso das aplicações pertencem às respectivas identidades.

A [raiz ObjectStorage](../../stacks/object-storage/main.tf) cria o bucket de Faturas. A [raiz de observabilidade](../../stacks/observability/main.tf) usa uma instância por backend. Cada chamada recebe um nome distinto e acompanha o state da raiz que a declarou.

O bucket usa `force_destroy = false`. A desmontagem exige tratar previamente os objetos existentes.

[Implementação](main.tf) · [Entradas](variables.tf) · [Saídas](outputs.tf) · [Consultas](data.tf) · [Versões](versions.tf) · [Testes](tests/object-storage.tftest.hcl)
