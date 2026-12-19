# Roteamento de stacks de domínio (opt-in)

Este contrato não habilita nenhum destino por padrão. O catálogo confiável
`aws-spoke.json` vem do Platform Team, montado pelo workflow. Seu mapa
`domainStacks` está vazio. O preview do Backstage não escreve nesse catálogo,
não é uma `IaCStack` executável e não pode obter uma role de execução.

## Fronteira de confiança

A chave do registro é
`<entity-tecnica>--<environment>--<domain>--<part>--<kind>--<reference>`.
`kind` é `object-storage` ou `database`; `part` é `pci` ou `non-pci`.
Cada registro tem somente `kind`, `domain`, `part`, `reference`,
`sourceRevision` (SHA Git completo revisado) e `enabled`. O CR no namespace
cadastrado precisa apontar para o repositório da POC e para
`foundation/stacks/domain-object-storage` ou `foundation/stacks/domain-database`,
conforme o registro. Seus `inputs` são exatamente `entity` lógica,
`environment`, `domain`, `part` e `reference`. O domínio não escolhe conta,
role, bucket de estado, caminho de código, política ou versão arbitrários.
A revisão confiável vem do registro, **não** da anotação GitOps do CR.
As validações de origem e contexto rejeitam o pedido antes de consultar a AWS.

Para `entity-a / uat / compras / non-pci / object-storage / dedicado`:

- Stack: `entity-a--uat--compras--non-pci--object-storage--dedicado`.
- Chave de estado: `backend/entity-a/uat/domains/compras/non-pci/object-storage/dedicado/terraform.tfstate`.
- Bridge: `/platform/entity-a/uat/domains/compras/non-pci/object-storage/dedicado`.
- Role de destino: `TerraformDomain-<32 caracteres hexadecimais>`, com prefixo
  de SHA-256 do array JSON compacto
  `["entity-a","uat","compras","non-pci","object-storage","dedicado"]`.

O bucket, a região do backend e a conta de destino continuam no cadastro
confiável. O nome físico e as tags do recurso são calculados na raiz
Terraform. A identidade da role, a origem, o escopo e o backend entram no
vínculo já conferido pela pipeline antes do uso do state. O slot da Faturas
dos Labs 20/21, seu backend, políticas e percurso de IAM não mudam.

## Antes de habilitar um slot em um lab descartável

1. Registrar a parte e o owner no catálogo, revisar o SHA das novas raízes e
   manter escrita de `aws-spoke.json` restrita ao Platform Team; o PR do
   consumidor contém só a intenção do recurso.
2. Implementar e validar no catálogo OPA os perfis `domain-object-storage`
   (`common`, `domain_object_storage`, `domain_bridge`) e `domain-database`
   (`common`, `domain_database`, `domain_bridge`) com cobertura exata de
   endereços/IDs/tags da parte, regras privadas e aprovação humana. A resolução
   já barra perfis ausentes; o gate OPA bloqueia módulo faltando ou mudanças
   sem cobertura. Não usar os perfis legados para os novos recursos.
3. Dar ao runner somente o acesso ao backend e à chave/lockfile do slot;
   permitir que `TerraformClient` assuma apenas a role dedicada aprovada, e
   restringir a role aos recursos desse slot e à escrita no prefixo de Bridge.
   Conceder ao ESO somente a leitura de metadados daquele escopo. A aplicação
   não lê o state nem usa a role do runner. Não criar nenhuma dessas permissões
   automaticamente a partir do CR.
4. Apontar um Application da Argo CD para a intenção **revisada**, não para
   os arquivos de preview. Separar a identidade do ServiceAccount e o acesso
   da aplicação por parte. Para DB, comprovar sub-redes distintas para as
   duas partes; se o baseline ainda não as fornece, não habilitar o slot.
5. Só então habilitar a combinação exata e confirmar plan/apply, Bridge/ESO,
   contas, ausência de acesso entre partes e teardown da infraestrutura
   descartável. Não migrar o state existente; um recurso tem um escritor.

## Flags no mesmo commit aprovado

Antes de STS, o executor valida a origem do slot e busca o seu
`sourceRevision`. Lê arquivos regulares de **exatamente esse commit**,
sem seguir links simbólicos ou aceitar flags no CR. O próprio `common.yaml` daquele SHA define o `configDirectory` (ou o ID técnico se ausente); o diretório nunca entra na identidade da execução:

- `foundation/config/<diretório-configurado>/<ambiente>/environment.yaml`:
  exige a identidade cadastrada, Management habilitado e os booleanos
  `core.eksPci` e `core.eksNonPci`.
- `eks.yaml`: mesmo merge recursivo do Terraform, nesta ordem: configuração
  global em `foundation/config`, configuração da entidade e configuração do
  ambiente. Objetos preservam campos herdados; outros valores são substituídos.
  exige os booleanos efetivos em `eks.clusters.pci` e
  `eks.clusters.nonPci`, iguais aos do ambiente.
- `foundation/config/<diretório-configurado>/<ambiente>/domains/<domínio>.yaml`:
  exige os mapas `objectStorage` e `database`, cada um com exatamente
  `pci` e `nonPci` booleanos. Só o recurso da parte selecionada é liberado.

Sem arquivos explícitos, com divergência ou com a parte/oferta desabilitada,
o executor responde `DomainFlagsNotAllowed` antes de consultar a AWS. Uma
anotação do CR, o HEAD do repo e os arquivos do Backstage não podem substituir
esse compromisso. Os slots legados não usam este gate.

Editar o YAML na branch não revoga o slot com SHA antigo. Ao retirar a
capacidade, retire primeiro os disparos do slot (GitOps/agenda/pedidos),
drene e confira as execuções pendentes com a Platform Team. Se for manter a
infraestrutura, preserve o state e exponha a retirada como suspensão ou
revogação revisada do slot, sem fazer destroy. Se for excluir, confirme o
dono e os consumidores, garanta backup quando necessário e use o fluxo
explícito de destroy, com a mesma identidade e state e aprovação do plano,
**antes** de desabilitar a flag no registro revisado. Confirme a desmontagem
e só então revogue ou atualize o SHA do slot para que não rode com as flags
antigas. Se a flag foi desativada antes do cleanup, o executor bloqueia
também novos destroys; recupere apenas o slot correto com mudança revisada,
sem mudar role, state, origem ou permissões. Nenhuma flag dispara um destroy.
