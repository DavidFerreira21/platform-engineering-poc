.DEFAULT_GOAL := help
SHELL := /bin/bash
STEPS := 01 02 03 04
UAT_STEPS := 13 14 15 16 17
DOMAIN_STEPS := 20 21
APP_STEPS := 22
OBS_UAT_STEPS := 26a 26b 26c
TARGETS := $(addprefix up-,$(STEPS) $(UAT_STEPS) $(DOMAIN_STEPS) $(APP_STEPS) $(OBS_UAT_STEPS))
.PHONY: domain-plan uat app-infra faturas check-faturas-image argo-ui apps-ui observability-uat help all up up-all-steps $(TARGETS) show-steps check-labs configure profiles prepare-uat-role preflight status
.NOTPARALLEL:

help:
	@printf '%s\n' 'make domain-plan     Mostra a proposta local (informe DOMAIN_CONFIG; ENVIRONMENT padrão uat)'
	@printf '%s\n' "make observability-uat Executa 26a, 26b e 26c após o Lab 22 (incluído em make all)" \
		"make up-26a           Solicita AMP, buckets e rede privada via IaCStack (aprovação e custo)" \
		"make up-26b           Instala Loki e Tempo no Management pelo Argo CD do Hub" \
		"make up-26c           Entrega e verifica Gateway e coletores pelo Argo CD local"
	@printf "%s\n" "make argo-ui          Publica o Argo Workflows por Gateway API e ALB HTTPS (incluído em make all, com custo)"
	@printf '%s\n' "make apps-ui          Publica Faturas e Ping por ALB HTTPS (opcional, com custo)"
	@printf '%s\n' 'make configure        Prepara contas, SSO e origem Git' 'make preflight        Confere ferramentas, configuração e sessão' 'make status           Consulta prontidão real dos labs' 'make up-XX            Confere dependências e instala uma etapa' 'make up               Instala o Hub: 01, 02, 03 e 04' 'make uat              Continua pelo Hub existente (13 a 17)' 'make app-infra        Cria bucket e Aurora da aplicação sem instalar a aplicação' 'make faturas          Publica Faturas no PCI e Ping no Non-PCI' 'make all              Monta Hub, Argo Workflows em ALB público pago, UAT, S3, Aurora, Faturas, Ping e observabilidade (26a–26c) com aprovação por plano' 'make up-all-steps     Mesmo que make up' 'make show-steps       Exibe os comandos de toda a trilha' 'make check-labs       Validação estática dos blocos de instalação'
	@printf '%s\n' 'make profiles         Cria os profiles AWS a partir de common.yaml (PROFILE=contoso-bank-uat para um só)'
	@printf '%s\n' 'make prepare-uat-role Prepara as tags locais da role de execução da UAT'

all: check-faturas-image up argo-ui uat app-infra faturas observability-uat

check-faturas-image:
	@bash labs/check-faturas-image.sh

up: up-all-steps

uat:
	@python3 labs/run_steps.py $(UAT_STEPS)

app-infra:
	@python3 labs/run_steps.py $(DOMAIN_STEPS)

# Preview only: shell receives the literal Make values as separate arguments.
domain-plan: export DOMAIN_CONFIG := $(value DOMAIN_CONFIG)
domain-plan: export ENVIRONMENT := $(value ENVIRONMENT)
domain-plan:
	@python3 -B labs/domain_plan.py --domain-config "$${DOMAIN_CONFIG}" --environment "$${ENVIRONMENT:-uat}"

faturas:
	@python3 labs/run_steps.py $(APP_STEPS)

up-all-steps:
	@python3 labs/run_steps.py $(STEPS)

$(TARGETS):
	@python3 labs/run_steps.py $(@:up-%=%)

show-steps:
	@python3 labs/run_steps.py --show $(STEPS) argo-ui $(UAT_STEPS) $(DOMAIN_STEPS) $(APP_STEPS) $(OBS_UAT_STEPS)

check-labs:
	@python3 labs/run_steps.py --check $(STEPS) argo-ui $(UAT_STEPS) $(DOMAIN_STEPS) $(APP_STEPS) $(OBS_UAT_STEPS) apps-ui

preflight:
	@bash labs/preflight.sh --tools
	@bash labs/preflight.sh --config
	@bash labs/preflight.sh --identity

status:
	@bash labs/preflight.sh --status

configure:
	@python3 -B labs/configure.py

profiles:
	@python3 -B labs/configure.py --profiles "$(PROFILE)"

prepare-uat-role:
	@python3 -B labs/configure.py --prepare-uat-role

argo-ui:
	@python3 labs/run_steps.py argo-ui

apps-ui:
	@python3 labs/run_steps.py apps-ui

observability-uat:
	@python3 labs/run_steps.py $(OBS_UAT_STEPS)
