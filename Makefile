.DEFAULT_GOAL := help
SHELL := /bin/bash
STEPS := 01 03 04 05
UAT_STEPS := 13 14 15 16 17
OPTIONAL_STEPS := 02 06
TARGETS := $(addprefix up-,$(STEPS) $(UAT_STEPS) $(OPTIONAL_STEPS))
.PHONY: uat argo-ui up-acceptance help all up up-all-steps $(TARGETS) show-steps check-labs configure profiles prepare-uat-role preflight status
.NOTPARALLEL:

help:
	@printf "%s\n" "make argo-ui          Publica o Argo Workflows por ALB HTTPS (opcional, com custo)"
	@printf '%s\n' 'make configure        Prepara contas, SSO e origem Git' 'make preflight        Confere ferramentas, configuração e sessão' 'make status           Consulta prontidão real dos labs' 'make up-XX            Confere dependências e instala uma etapa' 'make up               Instala o Hub: 01, 03, 04 e 05' 'make uat              Continua pelo Hub existente (13 a 17)' 'make all              Monta Hub e UAT com aprovação de cada plano' 'make up-all-steps     Mesmo que make up' 'make up-02 / up-06   Exercícios opcionais' 'make up-acceptance   Instala o Hub e executa os exercícios 02 e 06' 'make show-steps       Exibe os comandos, sem executar' 'make check-labs       Validação estática dos blocos de instalação'
	@printf '%s\n' 'make profiles         Cria os profiles AWS a partir de common.yaml (PROFILE=entity-a-uat para um só)'
	@printf '%s\n' 'make prepare-uat-role Prepara as tags locais da role de execução da UAT'

all: up uat

up: up-all-steps

uat:
	@python3 labs/run_steps.py $(UAT_STEPS)

up-all-steps:
	@python3 labs/run_steps.py $(STEPS)

up-acceptance:
	@python3 labs/run_steps.py 01 02 03 04 05 06

$(TARGETS):
	@python3 labs/run_steps.py $(@:up-%=%)

show-steps:
	@python3 labs/run_steps.py --show $(STEPS) $(UAT_STEPS)

check-labs:
	@python3 labs/run_steps.py --check $(STEPS) $(UAT_STEPS) $(OPTIONAL_STEPS) argo-ui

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
