.DEFAULT_GOAL := help
SHELL := /bin/bash
STEPS := 01 03 04 05 07
OPTIONAL_STEPS := 02 06 08
TARGETS := $(addprefix up-,$(STEPS) $(OPTIONAL_STEPS))
.PHONY: up-acceptance stage-iacstack-ecr check-iacstack-mode help all up up-all-steps $(TARGETS) show-steps check-labs configure profiles prepare-uat-role preflight status
.NOTPARALLEL:
export ECR VERSION IACSTACK_SOURCE SOURCE_SHA IACSTACK_BUNDLE IACSTACK_OUTPUT

help:
	@printf '%s\n' 'make configure        Prepara contas, SSO e origem Git' 'make preflight        Confere ferramentas, configuração e sessão' 'make status           Consulta prontidão real dos labs' 'make up-XX            Confere dependências e instala uma etapa' 'make up               Instala o Hub: 01, 03, 04, 05 e 07' 'make all             Mesmo que make up' 'make up-all-steps     Mesmo que make up' 'make up-02/06/08     Executa exercícios opcionais' 'make show-steps       Exibe os comandos, sem executar' 'make check-labs       Validação estática dos blocos de instalação'
	@printf '%s\n' 'make up ECR=1 VERSION=v0.1.0-alpha.3  Instala candidata privada no Hub limpo' 'make stage-iacstack-ecr ECR=1 VERSION=...  Copia os artefatos para o ECR privado'
	@printf '%s\n' 'make profiles         Cria os profiles AWS a partir de common.yaml (PROFILE=entity-a-uat para um só)'
	@printf '%s\n' 'make prepare-uat-role Prepara as tags locais da role de execução da UAT'

all up: up-all-steps

up-all-steps: check-iacstack-mode
	@python3 labs/run_steps.py $(STEPS)

up-acceptance: check-iacstack-mode
	@python3 labs/run_steps.py 01 02 03 04 05 06

$(TARGETS): check-iacstack-mode
	@python3 labs/run_steps.py $(@:up-%=%)

check-iacstack-mode:
	@bash -c 'source labs/iacstack-release-mode.sh; rc_validate'

stage-iacstack-ecr: check-iacstack-mode
	@bash labs/stage-iacstack-ecr.sh

show-steps:
	@python3 labs/run_steps.py --show $(STEPS)

check-labs:
	@python3 labs/run_steps.py --check $(STEPS) $(OPTIONAL_STEPS)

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
