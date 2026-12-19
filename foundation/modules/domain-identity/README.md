# Identidade estável de capabilities de domínio

Este módulo não usa provider. Ele transforma a tupla técnica
`entity/environment/domain/part/kind/reference` em nomes físicos estáveis e
no prefixo de metadados do GitOps Bridge. A plataforma valida a mesma tupla
antes de escolher state, conta e perfil. Esta parte do contrato não concede
acesso nem altera os nomes das stacks históricas.

`terraform test` exercita as duas partes, domínios distintos e referências
adicionais sem credenciais ou SDK da AWS.
