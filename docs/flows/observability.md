# Fluxo de observabilidade

[← Arquitetura](../architecture.md) · [ADR-0010](../adr/0010-observability-topology.md) · [Observability Plane](../../observability-plane/README.md) · [Padrões em avaliação](../../README.md#três-fluxos-centrais-da-poc)

O fluxo descreve a **topologia-alvo da POC**. A [trilha da Spoke](../../labs/26a-uat-observability-infra.md) prepara a parte UAT, sem depender do Grafana no Hub. O Argo CD do Hub entrega Loki e Tempo no Management e a intenção Terraform de AMP/S3; o Argo CD local entrega Gateway e coletores. PCI e Non-PCI usam NodePort privado para ingestão OTLP sem TLS e sem autenticação do produtor, somente para sinais fictícios da UAT. O envio de métricas ao AMP mantém HTTPS e SigV4. A PrivateLink de leitura do Grafana é um caminho separado. O IaCStack já expõe sinais operacionais no ensaio inicial do Simulator. A coleta, os backends e a consulta central entram nas Etapas 26–27, começando por Management, PCI e Non-PCI em UAT. O diagrama mostra uma conta de Environment por vez. UAT e PROD seguem o mesmo modelo com recursos e permissões próprios.

![Topologia-alvo com Grafana na conta da Plataforma, Collectors por EKS, AMP por ambiente e Loki e Tempo no Management EKS](observability-flow.png)

[Abrir diagrama em tamanho completo](observability-flow.png)

[Onde ficam as VPCs e a PrivateLink planejada para leitura](../infrastructure/README.md#privatelink-para-a-leitura-de-telemetria).

## Caminhos de ingestão e consulta

| Origem | Métricas | Logs e traces |
| :--- | :--- | :--- |
| EKS Non-PCI | OTel Collector local → AMP do ambiente via `remote_write` | OTel Collector local → OTel Gateway do Management EKS |
| EKS PCI da UAT descartável | OTel Collector local → AMP autorizado | OTel Collector local → Gateway autorizado |
| Management EKS | OTel Collector local → AMP do ambiente, incluindo o scrape do Argo CD local | OTel Collector local → Gateway no próprio cluster |
| Hub da Plataforma | Métricas operacionais essenciais → CloudWatch do Hub | Logs e demais sinais operacionais aplicáveis → CloudWatch do Hub |

A etapa planejada de consulta do Hub valida quais sinais chegam ao CloudWatch e como correlacioná-los com os Events na API Kubernetes. Os Events continuam disponíveis para inspeção na API conforme a retenção do cluster.

O Gateway encaminha logs ao **Loki** e traces ao **Tempo**. Os dois backends rodam no Management EKS e persistem seus blocos no S3 do ambiente. Traces entram quando o componente estiver instrumentado e configurado para exportá-los. Na fase posterior de consulta, o Grafana usará o AMP para métricas e as APIs de Loki e Tempo para logs e traces. O S3 armazena os blocos dos backends. A consulta passa pelas APIs de leitura de Loki e Tempo. Os Collectors usam `remote_write` com IAM/SigV4 para enviar métricas ao AMP, inclusive no Management EKS.

No Management EKS, por exemplo, o Argo CD local expõe métricas Prometheus de saúde e sincronização. O Collector faz o scrape e envia as séries diretamente ao AMP. O AMP armazena e disponibiliza séries para consulta, portanto o scrape pode funcionar com o Collector e sem um servidor Prometheus autogerenciado no cluster. [Métricas do Argo CD](https://argo-cd.readthedocs.io/en/stable/operator-manual/metrics/) · [Ingestão de métricas no AMP](https://docs.aws.amazon.com/prometheus/latest/userguide/AMP-ingest-methods.html)

## Fronteiras e ownership

| Recurso | Responsabilidade |
| :--- | :--- |
| Collectors, Gateway, Loki e Tempo | O Platform Team define os perfis; o Argo do Hub entrega Loki e Tempo no Management, e o Argo local entrega Gateway e Collectors. |
| AMP, S3, conectividade privada, Grafana e IAM | Platform Team provisiona os recursos AWS declarativamente por Terraform e concede acessos por origem e destino. |
| Instrumentação da aplicação | A squad instrumenta código e configura a exportação no próprio repositório. Argo CD local entrega os manifests nos clusters autorizados. |
| Alertas e dashboards | A plataforma mantém o baseline de coleta, saúde e falhas de ingestão. As squads definem os sinais da aplicação e os limites operacionais do seu Domain. |

O Managed Grafana usa uma conexão à VPC da Plataforma e consulta Loki/Tempo via **Resource Endpoint**, **Resource Configuration SINGLE** compartilhada com o Hub por AWS RAM e **Resource Gateway** da UAT. O destino é o DNS do ALB interno reconciliado pela Gateway API no Management. Um proxy autentica o workspace e só passa rotas de leitura. O hostname de consulta é privado no Hub e precisa corresponder ao certificado do ALB. A escrita OTLP continua independente; nem ingestão, nem S3, nem API Kubernetes são destinos de consulta. O Grafana consulta AMP pela API AWS, com IAM cross-account. Confira DNS, TLS, acesso negativo, dados conhecidos e consulta AMP antes e depois do anexo VPC no [Lab 26e](../../labs/26e-hub-private-observability.md).

Atribuir Entity, Environment, cluster e serviço aos sinais de forma consistente. Para diagnóstico, correlacionar estado e Events da API Kubernetes com a revisão Git, a aplicação Argo CD, a execução do Workflow e as status do IaCStack. Aplicar políticas de conteúdo e acesso antes da ingestão e testar consulta com identidades de escopos distintos. Excluir credenciais, dados sensíveis, conteúdo de planos e state da telemetria. Preferir dimensões de cardinalidade controlada para métricas.

## Critérios de aceite

| Etapa | Evidência esperada |
| :--- | :--- |
| **26a–26c — Spoke UAT** | Consultar uma série do Argo CD local no AMP e um log e um trace de teste do Non-PCI no Loki e no Tempo. Consultar as sondas do Faturas no Loki pelo rótulo do cluster PCI. O [guia de aceite](../../labs/apoio/observability-uat.md) não depende de Grafana. |
| **26d–26e — Hub** | Consultar os três sinais no Grafana, validar a leitura privada de Loki/Tempo, abrir os dois dashboards e conferir o CloudWatch existente. Aceite na AWS ainda pendente. |
| **27 — Falha controlada** | Interromper o Gateway em UAT. Confirmar no AMP amostras dos workloads com horário posterior ao início da falha. Gerar logs e traces identificáveis durante a interrupção e confirmar o alerta de um check fora do Management EKS. Após a recuperação, medir a fila entregue e a perda. Registrar custo de ingestão, consulta e armazenamento. |
| **30 — PCI, quando autorizado** | Testar acesso à ingestão e consulta com identidades PCI e Non-PCI. Confirmar que acessos indevidos são negados no backend e que permissões na fonte de dados refletem a fronteira aprovada. |
| **31 — PROD, quando provisionado** | Validar workspaces, armazenamento, identidade e consultas segregadas. Repetir a falha controlada em UAT e confirmar continuidade dos sinais de PROD. |

Na falha isolada do Gateway, Loki e Tempo podem continuar servindo consultas existentes enquanto os backends permanecem saudáveis. Se todo o Management EKS ficar indisponível, Loki e Tempo também deixam de servir consultas temporariamente. Os blocos já persistidos ficam no S3, e o AMP continua recebendo métricas dos workloads cujos Collectors seguem operacionais. A recuperação da fila depende da configuração e da capacidade do Collector. Testar persistência se o aceite exigir entrega após reinício do Collector. [Resiliência dos Collectors](https://opentelemetry.io/docs/collector/resiliency/) · [Permissões de datasources no Managed Grafana](https://docs.aws.amazon.com/grafana/latest/userguide/data-source-permissions.html)

[← Arquitetura](../architecture.md) · [Etapas de observabilidade e operação](../learning-roadmap.md#fase-6--observabilidade-operação-e-governança)
