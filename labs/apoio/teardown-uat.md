# Teardown da UAT

Se o Lab 26e foi executado, siga primeiro a [desmontagem de leitura do Hub](../26e-hub-private-observability.md#desmontar): remova o consumidor, a configuração compartilhada e o Gateway privado antes de remover a VPC ou o cluster Management. A etapa não faz parte do `make all`.

Faça a desmontagem usando o Hub em execução e a mesma revisão e chaves de state da instalação. Confira conta, região, recursos e custos. Não exclua a Application, o IaCStack, as roles ou o state para tentar apagar recursos externos.

A cadência do lab é subir, testar e desmontar. Depois do teste web, retire os ALBs no mesmo ciclo; a reserva PRD não faz parte da operação. O backend S3 e o histórico de state ficam fora do teardown da infraestrutura.

No Hub, as solicitações desta revisão ficam em `contoso-bank-uat`. Confira o inventário com `hub -n contoso-bank-uat get iacstacks`. Esta revisão opera somente os destinos e chaves `contoso-bank`; para desmontar uma instalação com outra identidade, use a revisão que criou seus recursos e preserve os states.

Se executou a fase de observabilidade, remova o NodePort privado, os backends e os recursos de telemetria conforme o [teardown de observabilidade](observability-uat.md#3-desmontar-na-ordem-inversa) **antes de destruir os EKS ou a rede**.

0. Se usou [`make apps-ui`](spoke-apps-alb.md#desmontar), mantenha Hub, Management, PCI e Non-PCI ativos e remova primeiro as duas Applications de publicação e os Ingresses. Aguarde a remoção dos ALBs no ELBv2 da UAT antes de destruir EKS, sub-redes ou VPC; não remova finalizers à força. O certificado ACM não é apagado automaticamente.
1. Se houver aplicação consumidora, suspenda o deploy e remova workloads e volumes por seu fluxo autorizado. Remova o consumo do Bridge e os add-ons da UAT que dependem dos clusters, sem desativar o executor no Hub. Se o Lab 22 foi executado com Helm, siga a [desmontagem do Lab 22](../22-uat-faturas.md#desmontagem) para retirar Faturas e Ping por meio das Applications no Argo local, preservando os namespaces compartilhados e a infraestrutura até os passos próprios. Um ambiente do protótipo antigo com Crossplane exige seguir o teardown da revisão que o instalou, sem remover CRDs ou finalizers à força. Depois remova a stack `contoso-bank-uat-faturas-identity` na UAT. Depois de retirar os registros de PCI e Non-PCI do Argo local, remova também a stack de bootstrap `contoso-bank-uat-argocd-local-identity`, antes dos EKS. Não destrua as roles Client, Execution e ESO de bootstrap.
2. Se as ofertas foram instaladas, peça destroy explícito de `contoso-bank-uat-database` e `contoso-bank-uat-object-storage`. Confirme qual política de snapshot do Aurora se aplica. O bucket **não esvazia automaticamente**; só remova dados fictícios após autorização e conferência do conteúdo.
3. Peça destroy da stack `contoso-bank-uat-eks`, aguarde, então destrua Network e, por último, IAM. Revise e aprove separadamente cada plano de destroy no Argo Workflows. Se houver erro parcial, use o mesmo state e corrija antes de continuar.
4. Confirme ausência dos EKS, do banco, do bucket da aplicação e da rede que o lab criou. Confirme que os parâmetros SSM gerenciados foram removidos. Preserve Client, Execution, ESO de bootstrap e os buckets de state.
5. Somente depois siga o [teardown do Hub](../../workflow-plane/argocd/hub/teardown.md).

## Limpeza definitiva e próxima execução

O teardown comum preserva os backends. Quando a limpeza definitiva dos buckets também estiver autorizada, aguarde o destroy de todas as stacks e do Hub. Confira a ausência de execuções, locks, recursos gerenciados no state e dados de outros ambientes. Verifique todas as versões e marcadores de exclusão. A remoção definitiva apaga também o histórico de recuperação. Consulte a [remoção do backend do Hub](../../foundation/stacks/README.md#desmontar-o-hub-e-remover-o-bucket) e o [procedimento para recomeçar](../README.md#recomeçar-depois-da-desmontagem).

## Revisão de destruição

Para as stacks Terraform, mantenha o controller e a pipeline ativos. Use uma revisão publicada com `spec.lifecycle.destroy: true` na intenção correspondente, sem mudar nome, namespace ou chaves de state; sincronize a Application dessa stack, confira o plano do Argo Workflows e aprove o destroy explicitamente. Confirme o resultado no IaCStack e a ausência do recurso na AWS antes de seguir. Só depois retire as intenções e Applications que poderiam recriá-lo. Use uma revisão de operação isolada e fixe o SHA apenas nas Applications selecionadas. Mantenha a `main` de montagem sem solicitações de destroy. [Detalhes do contrato de destruição](../../docs/flows/iacstack.md#5-dependências-e-destruição).

Se o ambiente foi criado antes do split, use o catálogo e a pipeline **da revisão antiga**. A trilha nova não migra nem destrói silenciosamente o state de `spoke-foundation`.
