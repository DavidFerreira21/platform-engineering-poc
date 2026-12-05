#!/usr/bin/env bash
# Public, temporary TCP entry point for the disposable Hub, not an Argo CD resource.
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
source labs/hub.sh

case "${1:-}" in
  up|down) ;;
  *) printf 'Uso: bash labs/argo-ui-preview.sh up|down\n' >&2; exit 2 ;;
esac
hub_connect
ns=argo-workflows
svc=argo-workflows-ui-preview
vpc_id="$(aws_hub eks describe-cluster --name platform-hub --query cluster.resourcesVpcConfig.vpcId --output text)"
[[ "$vpc_id" == vpc-* ]]

case "$1" in
  up)
    public_subnets="$(aws_hub ec2 describe-subnets --filters "Name=vpc-id,Values=$vpc_id" \
      'Name=tag:Tier,Values=public-lb' 'Name=tag:kubernetes.io/role/elb,Values=1' \
      'Name=state,Values=available' \
      --query 'length(Subnets[?AvailableIpAddressCount >= `8`])' --output text)"
    if ! [[ "$public_subnets" =~ ^[1-9][0-9]*$ ]]; then
      printf 'Sem sub-rede pública do NLB no Hub. Rode make up-01 com esta revisão e revise o plano antes de repetir o Lab 03.\n' >&2
      exit 1
    fi
    hub -n "$ns" get svc argo-workflows-server -o json |
      jq -e --arg name "$svc" --arg ns "$ns" '
        .spec.selector as $selector |
        [.spec.ports[] | select(.port == 2746) | .targetPort] as $target |
        if ($selector | length) == 0 or ($target | length) != 1 or $target[0] == null
        then error("Service do Argo sem seletor ou porta 2746 esperada")
        else {
          apiVersion:"v1", kind:"Service",
          metadata:{name:$name,namespace:$ns,
            labels:{"app.kubernetes.io/part-of":"platform-engineering-lab"},
            annotations:{"service.beta.kubernetes.io/aws-load-balancer-scheme":"internet-facing",
              "service.beta.kubernetes.io/aws-load-balancer-nlb-target-type":"ip",
              "service.beta.kubernetes.io/aws-load-balancer-attributes":"load_balancing.cross_zone.enabled=true"}},
          spec:{type:"LoadBalancer",loadBalancerClass:"eks.amazonaws.com/nlb",
            selector:$selector,ports:[{name:"https",protocol:"TCP",port:443,targetPort:$target[0]}]}
        } end' |
      hub -n "$ns" apply -f -
    if ! hub -n "$ns" wait --for=jsonpath='{.status.loadBalancer.ingress[0].hostname}' \
      "service/$svc" --timeout=8m; then
      hub -n "$ns" describe service "$svc" >&2 || true
      printf 'O NLB não recebeu hostname a tempo. Use o teardown ao abandonar o teste.\n' >&2
      exit 1
    fi
    host="$(hub -n "$ns" get "service/$svc" -o jsonpath='{.status.loadBalancer.ingress[0].hostname}')"
    [[ -n "$host" ]]
    printf '\nArgo Workflows (Lab 03): https://%s\n' "$host"
    printf 'HTTPS autoassinado: confira o SHA-256 do certificado antes de usar o token. Veja labs/03-argo-workflows.md.\n'
    ;;
  down)
    host="$(hub -n "$ns" get service "$svc" --ignore-not-found \
      -o jsonpath='{.status.loadBalancer.ingress[0].hostname}')"
    hub -n "$ns" delete service "$svc" --ignore-not-found --wait=true --timeout=8m
    if [[ -n "$host" ]]; then
      nlb_arn="$(aws_hub elbv2 describe-load-balancers \
        --query "LoadBalancers[?VpcId=='$vpc_id' && DNSName=='$host'].LoadBalancerArn | [0]" --output text)"
      if [[ -n "$nlb_arn" && "$nlb_arn" != None ]]; then
        aws_hub elbv2 wait load-balancers-deleted --load-balancer-arns "$nlb_arn"
      fi
    fi
    printf 'Service público do Argo removido. O teardown do Hub ainda confere a lista de balanceadores da VPC.\n'
    ;;
esac
