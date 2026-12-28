# Laravel Docker module — run from repo root (`make up`) or: make -C docker <target>
#
#   make env
#   make up                  # develop
#   make up ENV=prod         # production (HTTP)
#   make up ENV=prod SSL=1   # production + Let's Encrypt
#   make artisan cmd="migrate"
#
# Shell equivalents (no Make required):
#   ./scripts/dev.sh up
#   ./scripts/prod.sh up --ssl

SHELL := /bin/sh

DOCKER_DIR := $(dir $(abspath $(lastword $(MAKEFILE_LIST))))
ENV_FILE  := $(DOCKER_DIR).env
ENV_EXAMPLE := $(DOCKER_DIR).env.example
# e.g. laravel_deploy — must match folder name under project root
DEPLOY_DIR := $(notdir $(patsubst %/,%,$(DOCKER_DIR)))

ENV ?= dev
SSL ?= 0

.DEFAULT_GOAL := help

SCRIPTS := $(DOCKER_DIR)scripts
STACK := DEPLOY_DIR=$(DEPLOY_DIR) STACK_ENV=$(ENV) SSL=$(SSL) SKIP_BUILD=$(SKIP_BUILD) ENV_FILE="$(ENV_FILE)" "$(SCRIPTS)/stack.sh"

.PHONY: help env ensure-env build up down restart stop start ps logs \
	shell bash artisan composer npm migrate migrate-fresh seed \
	optimize key storage-link horizon-status queue vite pull \
	db-backup db-restore ssl-logs

help:
	@echo "Docker module targets (ENV=dev|prod, SSL=0|1)"
	@echo ""
	@echo "  make env                 Create laravel_deploy/.env from .env.example"
	@echo "  make build               Build images"
	@echo "  make up                  Start stack (detached, build)"
	@echo "  make up ENV=prod SSL=1   Production + Let's Encrypt"
	@echo "  make down                Stop and remove containers"
	@echo "  make rebuild             Down and Up again"
	@echo "  make restart             Restart services"
	@echo "  make ps / logs           Status / follow logs (s=service)"
	@echo "  make shell               Shell in app container"
	@echo "  make artisan cmd=\"...\"   php artisan ..."
	@echo "  make composer cmd=\"...\"  composer ..."
	@echo "  make migrate / seed      DB helpers"
	@echo "  make db-backup           mysqldump -> laravel_deploy/backups/db"
	@echo "  make db-restore file=..  restore (.sql/.sql.gz|--latest)"
	@echo "  make ssl-logs            Follow certbot logs"
	@echo "  make optimize            config/route/view cache"
	@echo "  make vite                Start Vite profile (dev)"
	@echo ""
	@echo "Scripts (same commands, no Make):"
	@echo "  ./scripts/dev.sh up"
	@echo "  ./scripts/prod.sh up --ssl"
	@echo "  ./scripts/dev.sh artisan migrate"
	@echo ""
	@echo "Examples:"
	@echo "  make up ENV=prod"
	@echo "  make up ENV=prod SSL=1"
	@echo "  make logs s=app"
	@echo "  make artisan cmd=\"migrate --force\""

env:
	@$(STACK) env

ensure-env:
	@if [ ! -f "$(ENV_FILE)" ]; then \
		cp "$(ENV_EXAMPLE)" "$(ENV_FILE)"; \
		echo "Created $(ENV_FILE) from example"; \
	fi

build: ensure-env
	@$(STACK) build

up: ensure-env
	@chmod +x "$(SCRIPTS)/stack.sh" "$(SCRIPTS)/dev.sh" "$(SCRIPTS)/prod.sh" "$(SCRIPTS)/certbot-loop.sh" 2>/dev/null || true
	@$(STACK) up

down: ensure-env
	@$(STACK) down

rebuild-prod: ensure-env
	make down && make up EMV=prod

stop: ensure-env
	@$(STACK) stop

start: ensure-env
	@$(STACK) start

restart: ensure-env
	@$(STACK) restart $(s)

ps: ensure-env
	@$(STACK) ps

logs: ensure-env
	@$(STACK) logs $(s)

ssl-logs: ensure-env
	@$(STACK) ssl-logs

shell bash: ensure-env
	@$(STACK) shell

artisan: ensure-env
	@$(STACK) artisan $(cmd)

composer: ensure-env
	@$(STACK) composer $(cmd)

npm: ensure-env
	@$(STACK) npm $(cmd)

migrate: ensure-env
	@$(STACK) migrate

migrate-fresh: ensure-env
	@$(STACK) migrate-fresh

seed: ensure-env
	@$(STACK) seed

key: ensure-env
	@$(STACK) key

storage-link: ensure-env
	@$(STACK) storage-link

optimize: ensure-env
	@$(STACK) optimize

horizon-status: ensure-env
	@$(STACK) horizon-status

queue: ensure-env
	@$(STACK) queue $(cmd)

vite: ensure-env
	@STACK_ENV=dev SSL=0 ENV_FILE="$(ENV_FILE)" "$(SCRIPTS)/stack.sh" vite

pull: ensure-env
	@$(STACK) pull

db-backup: ensure-env
	@chmod +x "$(SCRIPTS)/backup-db.sh" "$(SCRIPTS)/lib.sh" 2>/dev/null || true
	@$(STACK) db-backup

db-restore: ensure-env
	@chmod +x "$(SCRIPTS)/restore-db.sh" "$(SCRIPTS)/lib.sh" 2>/dev/null || true
	@if [ -z "$(file)" ]; then \
		echo "Usage: make db-restore file=--latest   OR   file=path/to.sql.gz"; \
		exit 1; \
	fi
	@FORCE="$(FORCE)" $(STACK) db-restore "$(file)"
