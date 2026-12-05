.DEFAULT_GOAL := help
SHELL := /bin/bash
STEPS := 01 02 03 04 05 06 07 08
TARGETS := $(addprefix up-,$(STEPS))
.PHONY: help all up up-all-steps $(TARGETS) show-steps check-labs configure profiles prepare-uat-role preflight status
.NOTPARALLEL:

help:
	@printf '%s\n' 'make configure        Prepara contas, SSO e origem Git' 'make preflight        Confere ferramentas, configuração e sessão' 'make status           Consulta prontidão real dos labs' 'make up-01 ... up-08  Confere dependências e instala uma etapa' 'make up               Instala as etapas 01–08 em sequência' 'make all             Mesmo que make up' 'make up-all-steps     Mesmo que make up' 'make show-steps       Exibe os comandos, sem executar' 'make check-labs       Validação estática dos blocos de instalação'
	@printf '%s\n' 'make profiles         Cria os profiles AWS a partir de common.yaml (PROFILE=entity-a-uat para um só)'
	@printf '%s\n' 'make prepare-uat-role Prepara as tags locais da role de execução da UAT'

all up: up-all-steps

up-all-steps:
	@python3 labs/run_steps.py $(STEPS)

$(TARGETS):
	@python3 labs/run_steps.py $(@:up-%=%)

show-steps:
	@python3 labs/run_steps.py --show $(STEPS)

check-labs:
	@python3 labs/run_steps.py --check $(STEPS)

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
