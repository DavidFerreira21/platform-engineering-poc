# Etapa 16 — Argo CD local e External Secrets Operator

## Objetivo

Registrar apenas o Management da UAT no Argo CD central e instalar os dois charts via GitOps.

## O que será feito

Limitar os projetos existentes ao Hub, registrar o ARN do Management e sincronizar as Applications com versões fixas.

<!-- make:up -->
```bash
source labs/uat.sh
uat_connect 16
uat_ready entity-a-uat-eks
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

## O que observar

Aguardar Synced e Healthy antes da [Etapa 17](17-uat-bridge.md). Em caso de Forbidden, conferir a Access Entry da capability, o projeto e os bindings no Management.
