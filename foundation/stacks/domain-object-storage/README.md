# ObjectStorage reutilizável por domínio

Esta raiz é para **novas referências**, não para mover a stack de Faturas do
Lab 20. A identidade é a tupla `entity/environment/domain/part/kind/reference`.
O nome físico combina a conta e um digest estável, e os tags registram a
identidade legível. A raiz publica nome e região em
`/platform/<entity>/<environment>/domains/<domain>/<part>/object-storage/<reference>`.

O bucket conserva as proteções do módulo antigo: bloqueio público, ACL
desabilitada, criptografia SSE-S3, TLS obrigatório e sem apagar objetos à força.
Nenhuma role consumidora é criada, o bucket não autoriza acessos, e a
separação de acesso real depende da identidade de workload e da política
revisada do destino. Os tags não são autorização.

O Terraform não escolhe a conta, o backend, o profile ou o caminho do código a
partir dos dados livres de um pedido. A plataforma precisa registrar a
referência, delimitar IAM e política, estabelecer o binding do state e
habilitar a Application aprovada antes de execução. Nada aqui altera
`make all` ou emite manifestos que serão sincronizados automaticamente.

Teste offline com `terraform init -backend=false` e `terraform test` nesta
raiz. Os testes usam exclusivamente um provider mock; não é aceite AWS.
