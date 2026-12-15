# Hub — contexto e validação

[Voltar ao bootstrap](../01-platform-management-cluster.md)

## Por que fizemos assim

Como este é o primeiro cluster da POC, executamos o Terraform na máquina do operador com a sessão temporária do IAM Identity Center. O bucket S3 guarda o state da rede, do EKS e da capability desde o primeiro apply. O versionamento preserva o histórico e o lockfile protege contra gravações concorrentes. Depois do bootstrap, os componentes da plataforma rodam na AWS. As execuções do IaCStack terão um bucket central separado, na conta de plataforma, com chaves segregadas por destino e stack. [Backend do executor](../../foundation/iam/executor/README.md)

A VPC do Hub tem três subnets privadas de aplicação e três de database, uma de cada por AZ. O NAT Gateway regional dá saída às subnets de aplicação pelo Internet Gateway. As subnets de database mantêm a rota local. Há também três subnets públicas, uma por AZ, dedicadas ao ALB opcional do Argo Workflows e marcadas para descoberta pelo EKS Auto Mode. Elas têm rota direta ao Internet Gateway, mas não atribuem IP público automaticamente. Os nós e endpoints do EKS continuam nas subnets privadas de aplicação. O EKS Auto Mode usa as subnets de aplicação e os NodePools gerenciados `system` e `general-purpose`. [Módulo Network](../../foundation/modules/network/main.tf) · [Módulo EKS](../../foundation/modules/eks/main.tf)

> [!WARNING]
> No Hub descartável, a API do EKS aceita conexões de qualquer IPv4 (`0.0.0.0/0`). Isso facilita remontar o lab quando o IP do operador muda. Mantenha essa exceção fora de produção. O endpoint privado atende ao tráfego interno. A Access Entry dá à role SSO autorizada as permissões Kubernetes. O Argo CD gerenciado tem URL própria e usa o IAM Identity Center da organização para o login.

## Validar o Argo CD

Depois de instalar o Hub, siga o [teste manual de primeiro sync](primeiro-sync-argo-cd.md). Para consultas sem criar a Application de teste, veja [testes manuais do Hub](testes-eks.md#hub-e-argo-cd).
