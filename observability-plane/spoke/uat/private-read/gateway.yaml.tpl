apiVersion: gateway.k8s.aws/v1
kind: LoadBalancerConfiguration
metadata:
  namespace: observability
  name: uat-observability-read
spec:
  scheme: internal
  ipAddressType: ipv4
  sourceRanges: ${READ_SOURCE_RANGES}
  loadBalancerSubnets: ${READ_ALB_SUBNETS}
  loadBalancerAttributes:
    - key: routing.http.drop_invalid_header_fields.enabled
      value: "true"
  listenerConfigurations:
    - protocolPort: HTTPS:443
      defaultCertificate: "${READ_ACM_ARN}"
      sslPolicy: ELBSecurityPolicy-TLS13-1-2-2021-06
---
apiVersion: gateway.networking.k8s.io/v1
kind: Gateway
metadata:
  namespace: observability
  name: uat-observability-read
spec:
  gatewayClassName: eks-auto-alb
  infrastructure:
    parametersRef:
      group: gateway.k8s.aws
      kind: LoadBalancerConfiguration
      name: uat-observability-read
  listeners:
    - name: https
      protocol: HTTPS
      port: 443
      hostname: "${READ_HOSTNAME}"
      tls:
        mode: Terminate
        options:
          gateway.k8s.aws/certificate-arn: "${READ_ACM_ARN}"
      allowedRoutes:
        namespaces:
          from: Same
---
apiVersion: gateway.networking.k8s.io/v1
kind: HTTPRoute
metadata:
  namespace: observability
  name: uat-observability-read
spec:
  parentRefs:
    - name: uat-observability-read
      sectionName: https
  hostnames: ["${READ_HOSTNAME}"]
  rules:
    - backendRefs:
        - name: observability-read-proxy
          port: 8080
---
apiVersion: gateway.k8s.aws/v1
kind: TargetGroupConfiguration
metadata:
  namespace: observability
  name: uat-observability-read
spec:
  targetReference:
    name: observability-read-proxy
  defaultConfiguration:
    targetType: ip
    healthCheckConfig:
      healthCheckPath: /healthz
