# Aurora PostgreSQL dedicado por referência de domínio

Esta raiz provisiona **um cluster dedicado privado** e sua base inicial. Não é
um executor para adicionar uma base lógica a um Aurora compartilhado. Essa
oferta exigirá operação SQL autenticada e ownership próprios. Não use cada
pedido de domínio para subir dois clusters por padrão.

As duas partes precisam ter pools independentes de sub-redes de banco,
publicados pelo dono da rede. Sob `/platform/<entity>/<environment>/network`,
a raiz exige `vpc-id`, `database-pci-subnet-ids`,
`database-non-pci-subnet-ids`, `web-pci-subnet-ids` e
`web-nonpci-subnet-ids`. Não usa o `database-subnet-ids` legado. Cada pool
de banco deve ter duas ou mais AZs, pertencer à VPC esperada e não se
sobrepor aos outros pools. O SG só aceita PostgreSQL dos CIDRs da parte
escolhida, não da outra parte nem da internet; isso **não é isolamento por
namespace** nem evidência de conformidade. Aplicações ainda precisam de
identidade de workload, credenciais próprias e controles de acesso definidos
pelo ambiente. O cluster usa o perfil descartável do módulo existente.

**Não ativado na UAT desta revisão:** a rede atual publica apenas o pool
legado de banco. Uma revisão futura deve registrar os CIDRs explícitos de
cada parte, provar que não colidem com os CIDRs existentes e atualizar
Bridge/IAM/Política antes do primeiro plan real. Na UAT atual os 16 blocos do CIDR primário já estão alocados entre pools privados, egress e ALB. Uma opção futura é um CIDR secundário explicitamente aprovado, com sub-redes privadas cadastradas por parte e AZ, sem renumerar ou reaproveitar o pool legado. A raiz não cria sub-redes
nem altera a stack antiga, seus endereços de state ou seus parâmetros SSM.

O Bridge publica metadados em
`/platform/<entity>/<environment>/domains/<domain>/<part>/database/<reference>`;
o ARN do Secrets Manager não carrega o valor do segredo. Use
`terraform init -backend=false` e `terraform test` para os testes com provider
mock. Nenhum provisionamento foi validado na AWS.
