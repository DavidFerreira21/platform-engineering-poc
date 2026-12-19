# Argo CD gerenciado no EKS

Cria a EKS Capability for Argo CD, a role assumida pelo serviço e a associação de acesso ao cluster. A [raiz do Hub](../../stacks/platform-hub/main.tf) decide se a capability será habilitada.

Passe o nome de um cluster existente e a configuração da instância do IAM Identity Center. O mapa de grupos aceita `ADMIN`, `EDITOR` e `VIEWER` e exige pelo menos um grupo administrador. Os grupos e a instância são externos ao módulo.

Use `server_url` para acessar a interface e `capability_role_arn` para identificar a role de integração. A política de remoção da capability é `RETAIN`. Confira os recursos gerenciados antes de desmontar o Hub.

[Implementação](main.tf) · [Entradas](variables.tf) · [Saídas](outputs.tf) · [Consultas](data.tf) · [Versões](versions.tf)
