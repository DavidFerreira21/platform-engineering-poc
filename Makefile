.DEFAULT_GOAL := help
SHELL := /bin/bash
STEPS := 01 02 03 04
UAT_STEPS := 13 15 16 17
TARGETS := $(addprefix up-,$(STEPS) $(UAT_STEPS))
.PHONY: uat argo-ui help all up up-all-steps $(TARGETS) show-steps check-labs configure profiles prepare-uat-role preflight status
.NOTPARALLEL:

help:
	@printf "%s\n" "make argo-ui          Publica o Argo Workflows por ALB HTTPS (opcional, com custo)"
	@printf '%s\n' 'make configure        Prepara contas, SSO e origem Git' 'make preflight        Confere ferramentas, configuração e sessão' 'make status           Consulta prontidão real dos labs' 'make up-XX            Confere dependências e instala uma etapa' 'make up               Instala o Hub: 01, 02, 03 e 04' 'make uat              Continua pelo Hub existente (13, 15, 16 e 17)' 'make all              Monta Hub e UAT com aprovação de cada plano' 'make up-all-steps     Mesmo que make up' 'make show-steps       Exibe os comandos, sem executar' 'make check-labs       Validação estática dos blocos de instalação'
	@printf '%s\n' 'make profiles         Cria os profiles AWS a partir de common.yaml (PROFILE=entity-a-uat para um só)'
	@printf '%s\n' 'make prepare-uat-role Prepara as tags locais da role de execução da UAT'

all: up uat

up: up-all-steps

uat:
	@python3 labs/run_steps.py $(UAT_STEPS)

up-all-steps:
	@python3 labs/run_steps.py $(STEPS)

$(TARGETS):
	@python3 labs/run_steps.py $(@:up-%=%)

show-steps:
	@python3 labs/run_steps.py --show $(STEPS) $(UAT_STEPS)

check-labs:
	@python3 labs/run_steps.py --check $(STEPS) $(UAT_STEPS) argo-ui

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
