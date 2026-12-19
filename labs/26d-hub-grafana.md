# Etapa 26d — Grafana e AMP no Hub

## Objetivo

Consultar no Hub uma série já emitida pela Spoke UAT, com acesso do workspace limitado à leitura de um AMP. Nenhuma verificação daqui pressupõe Loki, Tempo ou PrivateLink de consulta.

## O que será feito

A [raiz Terraform](../foundation/stacks/observability-hub/README.md) cria Amazon Managed Grafana 12.4 na conta da Plataforma. Usuários entram pela instância IAM Identity Center existente. Em separado, a role do workspace assume uma role de leitura da UAT, restrita ao ARN do AMP do Lab 26a. Nenhum usuário precisa de uma chave AWS no Grafana.

Esta etapa é **opt-in e cobrada**, fora de `make all`. Conclua 26a–26c; confirme profiles SSO, contas, região, VPCs, sub-redes privadas e grupo administrador do workspace. Use um perfil autorizado para o backend S3 do Hub, com versionamento e lock. Esta validação não exige adicionar Container Insights nem copiar logs das aplicações para CloudWatch.

### Provisionar o workspace

Copie [lab.tfvars.example](../foundation/stacks/observability-hub/lab.tfvars.example) para um arquivo fora do Git e preencha com os valores **do Hub e da Spoke UAT verificados**, mantendo `private_read` e `endpoint_dns` desabilitados nesta etapa. Defina também `LAB_PLAN_FILE` como caminho absoluto e privado fora do Git. Não exponha os valores nem o plano ao público.

No terminal autorizado, confira o resultado de cada STS com as contas no arquivo. Depois revise o plano salvo antes do apply. O plano inicial deve criar o workspace, duas roles dedicadas, associação de grupo e o security group do Hub, sem endpoint ou ACM novos.

```bash
aws sts get-caller-identity --profile "$HUB_PROFILE"
aws sts get-caller-identity --profile "$UAT_PROFILE"
cd foundation/stacks/observability-hub
AWS_PROFILE="$HUB_PROFILE" terraform init -lockfile=readonly -backend-config="bucket=$HUB_STATE_BUCKET" -backend-config="region=$LAB_REGION" -backend-config="profile=$HUB_PROFILE"
terraform plan -var-file="$LAB_TFVARS" -out="$LAB_PLAN_FILE"
# Somente após aprovação do plano acima:
terraform apply "$LAB_PLAN_FILE"
terraform output
```

Volte à raiz do repositório. No Grafana, confira se o plugin **Amazon Managed Service for Prometheus** está disponível; se necessário, o administrador instala o plugin no catálogo antes do comando abaixo. O comando usa uma service account temporária do workspace, grava o datasource `uat-amp` por UID e revoga token e conta de bootstrap. Não usa token administrativo permanente.

```bash
python3 labs/observability-hub.py --profile "$HUB_PROFILE" --account "$HUB_ACCOUNT" --region "$LAB_REGION" \
  amp --workspace "$GRAFANA_WORKSPACE_ID" --amp-id "$UAT_AMP_ID" --amp-role "$UAT_AMP_READER_ARN"
```

## Resultado esperado

No Explore, selecione **AMP | UAT** e consulte `up{job="spoke-argocd-application-controller"}`. Durante operação normal e no intervalo válido, obtenha `1`. Registre a consulta antes do anexo VPC, para repetir após a Etapa 26e.

**CloudWatch do Hub:** verifique o grupo `/aws/eks/platform-hub/cluster` e eventos recentes, sem exportar o conteúdo de auditoria. A configuração Terraform do Hub habilita `api`, `audit`, `authenticator`, `controllerManager` e `scheduler`. A declaração não comprova ingestão no grupo de logs; logs stdout dos workloads são outra fonte. Se necessário, para o controller consulte logs e Events na API Kubernetes. Não marque o aceite AWS com base apenas no Terraform.

```bash
aws logs describe-log-streams --profile "$HUB_PROFILE" --region "$LAB_REGION" \
  --log-group-name /aws/eks/platform-hub/cluster --order-by LastEventTime --descending --limit 3 \
  --query 'logStreams[].{Tipo:logStreamName,Ultimo:lastEventTimestamp}'
```

Siga para o [Lab 26e](26e-hub-private-observability.md) para consulta de logs e traces e entrega dos dashboards.
