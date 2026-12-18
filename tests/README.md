# ✅ Testes

A suíte atual cobre contratos Kubernetes, schemas, controller IaCStack, runner, políticas, configuração Terraform e documentação. Os aceites reais das integrações AWS seguem os respectivos labs. A entrega do Lab 22 passa por validações da renderização Helm e da configuração GitOps sem exigir AWS. As evidências anteriores de Crossplane são históricas e não validam essa entrega.

- **Padrão:** testes locais, mocks e verificações estáticas sem recursos AWS reais.
- **Integração AWS:** habilitada apenas quando houver configuração e autorização específicas.
- **Qualidade:** validar links Markdown, manifests e caminhos do repositório ao evoluir os labs.

## Checagem estática dos guias

`make check-labs` valida os blocos que o Make executa. `make show-steps` mostra esses comandos sem executá-los. `python3 tests/check_docs.py` confere links e âncoras. Os exercícios manuais ficam em [labs/apoio](../labs/apoio/README.md).

## Entrega de aplicações (Lab 22)

`test_lab22_helm.py` valida a renderização dos charts de Faturas e Ping, seus destinos e a trava contra sobreposição com uma entrega anterior. O [teste Kind no GitHub Actions](../.github/workflows/validate.yml) usa o Argo CD para sincronizar o chart real de Ping, checar `/healthz`, corrigir drift e remover a aplicação sem apagar o namespace ou objetos alheios. Kind não comprova ESO, Pod Identity, Aurora ou S3 na AWS. O aceite dessas dependências está no [Lab 22](../labs/22-uat-faturas.md).

## Regressão do IaC Stack Controller

Os testes Go e envtest do controller ficam no [repositório oficial](https://github.com/iacstack/iac-stack-controller). Nesta POC, os testes validam o schema oficial, o chart OCI, os aliases, a resolução da fonte e o WorkflowTemplate. A suíte Kind instala a mesma release do catálogo e não acessa AWS.

```bash
python3 -m pip install PyYAML jsonschema
python3 -m unittest discover -s tests -p 'test_iacstack_contract.py'
docker buildx build --load -t iacstack-runner:local workflow-plane/terraform-executor
python3 tests/test_iacstack_resolution.py
```

O [exercício opcional do Simulator](../labs/apoio/iacstack-simulator.md) verifica o efeito do Workflow, do OPA, do claim e da ferramenta de IaC no Hub.

---

[← Página inicial](../README.md) · [Arquitetura](../docs/architecture.md) · [Roteiro prático](../docs/learning-roadmap.md)
