# Preview de um domínio pelo Make

O cadastro de domínio é uma declaração de negócio, não um CR do Kubernetes.
O alvo abaixo reaproveita o registro já versionado, confere seu vínculo com o
cadastro do ambiente e mostra o pacote esperado **sem montar infraestrutura**:

```sh
make domain-plan DOMAIN_CONFIG=data-plane/contoso-bank/domains/faturas/domain.yaml
make domain-plan DOMAIN_CONFIG=data-plane/contoso-bank/domains/faturas/domain.yaml ENVIRONMENT=uat
```

A saída JSON contém o time dono e, para cada parte PCI ou Non-PCI indicada,
o namespace no EKS existente daquela parte, a proposta de bucket privado
e a referência ao banco lógico Aurora PostgreSQL. A saída também identifica
domínio/ambiente/parte para a coleta compartilhada, sem sugerir que rótulos
controlem acesso. O campo opcional `parts` limita este preview; se omitido, entram as partes
habilitadas no baseline da Spoke. O namespace e a identidade de observabilidade
continuam previstos para cada parte selecionada, independentemente dos toggles
de bucket e banco.

O nome da pasta no Data Plane é o `configDirectory` cadastrado em `common.yaml`; o plano confere que o diretório pertence à entidade declarada. A configuração confiável tem duas camadas:

- Spoke: `foundation/config/<diretório-configurado>/<ambiente>/environment.yaml`,
  em `core.eksManagement`, `core.eksPci` e `core.eksNonPci`. Management
  é obrigatório. As duas partes devem concordar com os valores efetivos de
  `eks.clusters` (baseline `foundation/config/eks.yaml`, override opcional da entidade
  e depois override opcional do ambiente).
- Domínio: `foundation/config/<diretório-configurado>/<ambiente>/domains/<domínio>.yaml`,
  com `objectStorage` e `database`, cada um contendo `pci` e `nonPci`.
  Use somente booleanos `true` / `false`. O domínio só pode habilitar recursos
  para partes presentes no baseline da Spoke. O cadastro de negócio continua
  em `data-plane`; não precisa repetir dono ou identidade na configuração.

Por exemplo, esta configuração pede bucket somente na parte Non-PCI e banco
lógico somente na parte PCI:

```yaml
objectStorage: {pci: false, nonPci: true}
database: {pci: true, nonPci: false}
```

`false` omite a capacidade do preview. Não é solicitação de destroy e não
altera recursos existentes. Um toggle `true` não comprova implantação nem
substitui autorização, pré-requisitos de rede ou aprovação.
O registro não pode escolher conta AWS, role, state, ARN, sourceRef ou namespace
fora do contexto autorizado.

A proposta S3 é o contrato de preview compartilhado com Backstage:
`experience.iacstack.io/v1alpha1 / ObjectStorageProposal`. O nome é
`entity--environment--domain--part--reference` (até 63 caracteres,
sem truncamento; cada segmento só admite hífen simples), e `spec` carrega
separadamente `entity`, `environment`, `domain`, `part`, `reference`,
`private: true` e `execution: preview-only`. Não é um CR instalável.
A saída do Make não contém manifestos executáveis nem determina o nome físico,
o ARN, credenciais ou o backend do recurso. Não coloque o JSON em um path
observado pelo Argo CD. Não se trata de `terraform plan`.

`make uat` continua preparando IAM/rede/EKS/Bridge da Spoke.
`make app-infra` continua a trilha histórica de S3/Banco de Faturas e
`make all` não chama o alvo novo. O preview não escreve no Git, não chama
Terraform, kubectl ou AWS e não migra o state nem muda a posse dos recursos.
Uma capacidade executável nova exigirá um mapeamento aprovado pela plataforma
para origem, slot e chave de state próprios, política, IAM e Bridge; depois,
segue por PR, Argo CD e IaC Stack, preservando um escritor por recurso.
