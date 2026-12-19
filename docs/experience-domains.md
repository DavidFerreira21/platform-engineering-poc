# Domínios na Experience Layer

[Índice da documentação](README.md) · [Arquitetura](architecture.md) · [Personas e ownership](adr/0007-personas-and-developer-experience.md) · [Roteiro](learning-roadmap.md)

## O que é um domínio

Domínio é uma área de negócio, com um time dono explícito. A identidade lógica tem três partes: `entity / environment / domain`. A entidade e o ambiente definem o contexto; o domínio identifica quem é responsável pelo que roda nele. Um domínio pode habilitar a **parte PCI**, a **parte Non-PCI** ou ambas. São classificações de segurança, não zonas de disponibilidade da AWS.

## O que cada parte recebe

| Recurso | Padrão proposto |
| --- | --- |
| Execução | Um namespace no EKS já existente que corresponde à parte PCI ou Non-PCI. Criar um domínio não cria outro cluster. |
| Objetos | Um bucket S3 privado, separado da outra parte. |
| Dados | Um banco lógico Aurora PostgreSQL. Um banco lógico não exige um cluster Aurora dedicado por domínio, mas as partes PCI e Non-PCI não compartilham o mesmo cluster de banco. |
| Observabilidade | A infraestrutura pode ser compartilhada onde permitido; identificar os sinais por entidade, ambiente, domínio e classificação de segurança. Labels servem para identificar e consultar sinais, não para autorizar acesso. |

Cada aplicação pede os recursos padrão ou indica um recurso exclusivo autorizado por uma referência lógica estável. O menu do portal e o manifesto não carregam senhas, tokens, chaves ou credenciais de banco. A autorização vem da identidade e dos controles do ambiente, não da classificação declarada pelo solicitante.

## Como validar sem mudar o bootstrap

O primeiro exercício de composição do domínio é pelo **Make**, a partir de uma declaração reutilizável. Ele fica separado do bootstrap de ambiente; `make all` continua com a mesma responsabilidade. Depois, o Backstage pode consumir o mesmo contrato em vez de manter outro modelo de domínio.

O primeiro Golden Path no Backstage é mais estreito: prévia de um pedido de S3 privado. Ele não cria domínio, namespace, Aurora ou bucket. Para uma entrega real, o caminho pretendido é PR revisado no Git, Argo CD e IaC Stack. A prévia não é um manifesto que algum desses componentes sincroniza.

**Estado:** este documento define o padrão pretendido. O laboratório UAT tem recursos específicos dos exemplos existentes e não comprova que todos os domínios, as duas partes ou a separação física dos bancos estejam implantados ou validados. O exercício inicial não altera nem adota os recursos existentes.
