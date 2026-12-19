# Capacidades versionadas de domínio

Guarda sem recursos AWS, estado ou efeitos colaterais. Deriva a permissão para
cada par capacidade/parte da configuração canônica presente na mesma revisão
do código Terraform. Divergência ou ausência resulta em permissão falsa.
As duas raízes genéricas fazem disso um erro de validação de entrada do plan,
não uma mudança no número de recursos: desabilitar não solicita destruição.
O roteador valida também que arquivos vêm da revisão Git confiável.
