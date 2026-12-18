.DEFAULT_GOAL := help
SHELL := /bin/bash
STEPS := 01 02 03 04
UAT_STEPS := 13 14 15 16 17
DOMAIN_STEPS := 20 21
APP_STEPS := 22
OBS_UAT_STEPS := 26a 26b 26c
TARGETS := $(addprefix up-,$(STEPS) $(UAT_STEPS) $(DOMAIN_STEPS) $(APP_STEPS) $(OBS_UAT_STEPS))
.PHONY: uat app-infra faturas check-faturas-image argo-ui apps-ui observability-uat help all up up-all-steps $(TARGETS) show-steps check-labs configure profiles prepare-uat-role preflight status
.NOTPARALLEL:

help:
	@printf '%s\n' "make observability-uat Instala AMP, backends e OTel na UAT (também permite retomar só essa fase)"
	@printf "%s\n" "make argo-ui          Publica o Argo Workflows por ALB HTTPS (incluído em make all, com custo)"
	@printf '%s\n' "make apps-ui          Publica Faturas e Ping por ALB HTTPS (opcional, com custo)"
	@printf '%s\n' 'make configure        Prepara contas, SSO e origem Git' 'make preflight        Confere ferramentas, configuração e sessão' 'make status           Consulta prontidão real dos labs' 'make up-XX            Confere dependências e instala uma etapa' 'make up               Instala o Hub: 01, 02, 03 e 04' 'make uat              Continua pelo Hub existente (13 a 17)' 'make app-infra        Cria bucket e Aurora da aplicação sem instalar a aplicação' 'make faturas          Publica Faturas no PCI e Ping no Non-PCI' 'make all              Monta Hub, Argo Workflows em ALB público pago, UAT, S3, Aurora, Faturas, Ping e observabilidade com aprovação por plano' 'make up-all-steps     Mesmo que make up' 'make show-steps       Exibe os comandos de toda a trilha' 'make check-labs       Validação estática dos blocos de instalação'
	@printf '%s\n' 'make profiles         Cria os profiles AWS a partir de common.yaml (PROFILE=entity-a-uat para um só)'
	@printf '%s\n' 'make prepare-uat-role Prepara as tags locais da role de execução da UAT'

all: check-faturas-image up argo-ui uat app-infra faturas observability-uat

check-faturas-image:
	@bash labs/check-faturas-image.sh

up: up-all-steps

uat:
	@python3 labs/run_steps.py $(UAT_STEPS)

app-infra:
	@python3 labs/run_steps.py $(DOMAIN_STEPS)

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
