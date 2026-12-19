# Preview de um domínio pelo Make

O cadastro de domínio é uma declaração de negócio, não um CR do Kubernetes.
O alvo abaixo reaproveita o registro já versionado, confere seu vínculo com o
cadastro do ambiente e mostra o pacote esperado **sem montar infraestrutura**:

```sh
make domain-plan DOMAIN_CONFIG=data-plane/entity-a/domains/faturas/domain.yaml
make domain-plan DOMAIN_CONFIG=data-plane/entity-a/domains/faturas/domain.yaml ENVIRONMENT=uat
```

A saída JSON contém o time dono e, para cada parte PCI ou Non-PCI indicada,
o namespace no EKS existente daquela parte, a proposta de bucket privado
e a referência ao banco lógico Aurora PostgreSQL. A saída também identifica
domínio/ambiente/parte para a coleta compartilhada, sem sugerir que rótulos
controlem acesso. O campo opcional `parts` restringe a composição; se omitido,
o preview inclui as duas partes quando ambas estão no baseline do ambiente.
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
