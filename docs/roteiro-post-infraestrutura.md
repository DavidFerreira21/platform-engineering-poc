# Roteiro editorial — infraestrutura da POC Contoso Bank

Rascunho para o **terceiro post** da série. Este arquivo é um roteiro, não o artigo publicado nem um relatório de aceite.

**Título de trabalho:** Da VPC ao domínio: como o Terraform entrega a infraestrutura do Contoso Bank

**Pergunta de abertura:** O que a plataforma monta uma vez para um ambiente e o que ela precisa repetir cada vez que nasce um domínio? Começar com Faturas precisando de um lugar para rodar, um banco e um bucket; depois, perguntar o que muda se o próximo domínio for Compras.

## 1. Uma vez por ambiente

- Mostrar Hub e Spoke UAT no [mapa da infraestrutura](infrastructure/README.md), antes de abrir código. Hub coordena; a Spoke recebe rede, papéis IAM, clusters e serviços compartilhados.
- Explicar a [trilha de labs](../labs/README.md) de IAM, rede/VPC, EKS Management, EKS PCI/Non-PCI e Bridge. Um domínio não deveria recriar VPC ou EKS. Management é a base; os clusters de workload seguem as partes habilitadas no ambiente.
- Usar o diagrama do Spoke para separar o que já existe no lab, o que é opcional e o que ainda é topologia-alvo. Mostrar Contoso Bank como identidade lógica; explicar `entity-a` só quando for necessário ler caminhos técnicos e preservar referências existentes.

## 2. O que é repetido por domínio

- Definição: **entidade + ambiente + domínio**, com time dono e partes **PCI** e **Non-PCI**. Por parte habilitada, o padrão prevê namespace no EKS existente, S3 privado e um banco lógico Aurora PostgreSQL. Banco dedicado é uma oferta separada; não é o default implícito nem prova de isolamento.
- Mostrar duas camadas de configuração: `common.yaml` para identidade, contas, ambientes e regiões; configuração da Spoke para infraestrutura; configuração do domínio por ambiente para selecionar as capacidades compatíveis. A declaração de negócio do domínio não carrega conta, credenciais nem escolhe o backend.
- Fazer um primeiro exercício com [`make domain-plan`](../labs/domain-plan.md) e a [definição de domínio](experience-domains.md). Comparar Faturas e uma segunda declaração de exemplo, com nomes e referências diferentes. Dizer explicitamente que preview do Make **não é** `terraform plan` e não cria recursos.

## 3. Como o Terraform entra de verdade

- Abrir a intenção nos [Labs 20 — S3](../labs/20-uat-object-storage.md) e [21 — Aurora](../labs/21-uat-database.md). Mostrar o que é configuração do ambiente, o que é entrada de uma stack e o que o módulo provisiona, sem colar toda a pipeline no artigo.
- Mostrar o fluxo de uma mudança: **Git → Argo CD → IaCStack → Argo Workflows → Terraform**. Separar a revisão da intenção no Git da aprovação do plano gerado. O portal não substitui esse caminho.
- Mostrar por que a oferta pode ser reutilizada: domínio, parte e referência nas [raízes genéricas de S3](../foundation/stacks/domain-object-storage/README.md) e [Aurora dedicado](../foundation/stacks/domain-database/README.md). Origem, role e state vêm de um perfil autorizado. Não reaproveitar o state de Faturas para outro domínio. Conferir o funcionamento do roteamento genérico e das flags na revisão que for ao ar.
- Fechar o ciclo com o GitOps Bridge: Terraform publica metadados no SSM Parameter Store, ESO disponibiliza as referências, e a aplicação consome o recurso autorizado sem ler o state nem carregar senhas no Git. A implantação da aplicação é outra etapa, com Helm e Argo CD.

## Sequência sugerida depois deste post

1. **Infraestrutura em ação.** Uma execução curta: intenção no Git, plano, aprovação, recurso, metadados no Bridge e primeira leitura da aplicação. Mostrar apenas o fluxo realmente validado.
2. **Operação da plataforma.** Seguir uma métrica, um log e um trace no [fluxo de observabilidade](flows/observability.md). Diferenciar sinais vistos na Spoke de consulta central pelo Grafana ainda pendente, se esse for o estado no dia.
3. **Experience Layer.** Mostrar o que muda para quem pede um recurso pelo Backstage usando o mesmo contrato. Separar prévia do portal de PR enviado ou S3 criado. Não antecipar um Golden Path de criação de domínio antes de existir e ser testado.

## Evidências pra reunir antes de publicar

- Um diagrama legível e um diff pequeno de configuração comparando dois domínios.
- Um print sanitizado do preview e, se houver ensaio autorizado, do plano, aprovação e saída do Bridge. Não publicar IDs de conta, state, tokens, conteúdo de planos privados ou credenciais.
- Conferir a revisão exata usada no vídeo. Rotular o que foi validado offline/Kind, o que foi observado na AWS e o que ainda é alvo. Não confundir testes simulados do Terraform, consulta central pendente ou piloto de portal com provisão ponta a ponta.
