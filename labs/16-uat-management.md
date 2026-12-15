# Etapa 16 — Argo CD local e External Secrets Operator

## Objetivo

Registrar apenas o Management da UAT no Argo CD central e instalar os dois charts via GitOps.

## O que será feito

Vamos configurar o Management como destino do Argo CD central e instalar nele o Argo CD local e o ESO, sem instalar nada diretamente nos clusters de workload.

- `uat_connect` valida o destino e `uat_ready` confirma a stack anterior.
- O operador aplica o RBAC inicial e o NodePool pequeno no Management. É o bootstrap da autorização; Argo CD e ESO são entregues por GitOps. Os outros dois `apply` atualizam os projetos do Hub e registram o ARN e o repositório do Management.
- `uat_application` sincroniza os charts fixados; `wait` só libera a etapa quando ambos estão saudáveis.

<!-- make:up -->
```bash
source labs/uat.sh
uat_connect 16
uat_ready entity-a-uat-eks
uat_management apply -f foundation/stacks/eks/manifests/management-addons-rbac.yaml
uat_management apply -f foundation/stacks/eks/manifests/small-nodepool.yaml
repository="$(PYTHONPATH=labs python3 -Bc 'from check_config import origin_url; print(origin_url())')"
sed "s|HUB_EKS_ARN|$hub_arn|g" workflow-plane/argocd/hub/bootstrap/projects.yaml | hub apply -f -
sed -e "s|MANAGEMENT_EKS_ARN|$management_arn|g" -e "s|GIT_REPOSITORY|$repository|g" \
  workflow-plane/argocd/hub/bootstrap/uat.yaml | hub apply -f -
uat_application uat-argocd 10.17.0
uat_application uat-eso 2.15.0
hub -n argocd wait application/uat-argocd application/uat-eso --for=jsonpath='{.status.health.status}'=Healthy --timeout=15m
```

## Por que fizemos assim

O registro usa conectividade gerenciada da capability. O Argo CD local começa restrito ao namespace argocd, sem exposição externa. O ESO fica em external-secrets, sem webhook ou conversão de versões neste lab. A instalação dos CRDs usa server-side apply.

## Resultado esperado

As Applications `uat-argocd` e `uat-eso` estão `Synced` e `Healthy`. O ESO já pode receber a configuração de leitura do SSM, que entra no [Lab 17](17-uat-bridge.md).

## O que observar

Aguardar Synced e Healthy antes da [Etapa 17](17-uat-bridge.md). Em caso de Forbidden, conferir a Access Entry da capability, o projeto e os bindings no Management.
