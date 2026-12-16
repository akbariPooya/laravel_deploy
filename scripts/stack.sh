#!/usr/bin/env bash
# Shared CLI for Laravel Docker module (dev / prod).
#
# Prefer the thin wrappers:
#   ./scripts/dev.sh up
#   ./scripts/prod.sh up
#   ./scripts/prod.sh up --ssl
#
# Or call directly:
#   STACK_ENV=prod SSL=1 ./scripts/stack.sh up

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
source "${SCRIPT_DIR}/lib.sh"

usage() {
  cat <<EOF
Usage: stack.sh [--env=dev|prod] [--ssl] <command> [args...]

Commands:
  env                 Create .env from .env.example (if missing)
  build               Build images
  up                  Start stack (detached, build)
  down                Stop and remove containers
  stop | start        Stop / start services
  restart [service]   Restart (optional service name)
  ps                  Status
  logs [service]      Follow logs (default: all)
  ssl-logs            Follow certbot logs (prod + SSL)
  shell | bash        Shell in app container
  artisan <args...>   php artisan ...
  composer <args...>  composer ...
  npm <args...>       npm ...
  migrate             migrate --force
  migrate-fresh       migrate:fresh --force
  seed                db:seed --force
  key                 key:generate --force
  storage-link        storage:link --force
  optimize            config/route/view cache
  horizon-status      horizon:status
  queue [args...]      queue:work --queue=high,default,low ...
  vite                Start Vite profile (dev only)
  pull                Pull images
  db-backup           mysqldump -> backups/db
  db-restore <file>   restore (.sql / .sql.gz / --latest)
  help                This help

Examples:
  ./scripts/dev.sh up
  ./scripts/dev.sh artisan migrate
  ./scripts/prod.sh up --ssl
  ./scripts/prod.sh logs app
  FORCE=1 ./scripts/prod.sh db-restore --latest
EOF
}

# Optional flags before the command (wrappers may already set STACK_ENV / SSL).
while [[ $# -gt 0 ]]; do
  case "$1" in
    --env=*)
      STACK_ENV="${1#*=}"
      shift
      ;;
    --env)
      STACK_ENV="${2:?--env requires dev|prod}"
      shift 2
      ;;
    --ssl)
      SSL=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      break
      ;;
  esac
done

if [[ "${STACK_ENV}" != "dev" && "${STACK_ENV}" != "prod" ]]; then
  echo "Error: STACK_ENV must be dev or prod (got: ${STACK_ENV})" >&2
  exit 1
fi

CMD="${1:-help}"
if [[ $# -gt 0 ]]; then
  shift
fi

case "${CMD}" in
  help|-h|--help)
    usage
    ;;

  env)
    if [[ -f "${ENV_FILE}" ]]; then
      echo "Already exists: ${ENV_FILE}"
    else
      cp "${DOCKER_DIR}/.env.example" "${ENV_FILE}"
      echo "Created ${ENV_FILE} — edit COMPOSE_PROJECT_NAME / DB_* / SSL_*"
    fi
    ;;

  build)
    ensure_env
    # Sequential builds avoid OOM on small VPS (parallel bake can kill SSH).
    export COMPOSE_BAKE="${COMPOSE_BAKE:-false}"
    if [[ "${STACK_ENV}" == "prod" ]]; then
      dc build app
      dc build nginx
    else
      dc build app
    fi
    ;;

  up)
    ensure_env
    if [[ "${SSL}" == "1" ]]; then
      require_ssl_env
      chmod +x "${SCRIPT_DIR}/certbot-loop.sh" 2>/dev/null || true
    fi
    export COMPOSE_BAKE="${COMPOSE_BAKE:-false}"
    # Build images one-by-one, then start without a second parallel bake.
    if [[ "${SKIP_BUILD:-0}" != "1" ]]; then
      if [[ "${STACK_ENV}" == "prod" ]]; then
        echo "[stack] building app (sequential, low memory)..."
        dc build app
        echo "[stack] building nginx..."
        dc build nginx
      else
        dc build app
      fi
    fi
    dc up -d --no-build "$@"
    ;;

  down)
    ensure_env
    dc down "$@"
    ;;

  stop)
    ensure_env
    dc stop "$@"
    ;;

  start)
    ensure_env
    dc start "$@"
    ;;

  restart)
    ensure_env
    dc restart "$@"
    ;;

  ps)
    ensure_env
    dc ps "$@"
    ;;

  logs)
    ensure_env
    dc logs -f --tail=200 "$@"
    ;;

  ssl-logs)
    ensure_env
    dc logs -f --tail=200 certbot
    ;;

  shell|bash)
    ensure_env
    dc exec app sh
    ;;

  artisan)
    ensure_env
    dc exec app php artisan "$@"
    ;;

  composer)
    ensure_env
    dc exec app composer "$@"
    ;;

  npm)
    ensure_env
    dc exec app npm "$@"
    ;;

  migrate)
    ensure_env
    dc exec app php artisan migrate --force
    ;;

  migrate-fresh)
    ensure_env
    dc exec app php artisan migrate:fresh --force
    ;;

  seed)
    ensure_env
    dc exec app php artisan db:seed --force
    ;;

  key)
    ensure_env
    dc exec app php artisan key:generate --force
    ;;

  storage-link)
    ensure_env
    dc exec app php artisan storage:link --force
    ;;

  optimize)
    ensure_env
    dc exec app php artisan optimize
    ;;

  horizon-status)
    ensure_env
    dc exec app php artisan horizon:status
    ;;

  queue)
    ensure_env
    dc exec app php artisan queue:work --queue=high,default,low "$@"
    ;;

  vite)
    ensure_env
    if [[ "${STACK_ENV}" != "dev" ]]; then
      echo "Error: vite is only available in development" >&2
      exit 1
    fi
    docker compose \
      -f "${DOCKER_DIR}/docker-compose.yml" \
      -f "${DOCKER_DIR}/docker-compose.dev.yml" \
      --env-file "${ENV_FILE}" \
      --profile frontend \
      up -d vite
    ;;

  pull)
    ensure_env
    dc pull "$@"
    ;;

  db-backup)
    ensure_env
    chmod +x "${SCRIPT_DIR}/backup-db.sh" "${SCRIPT_DIR}/lib.sh" 2>/dev/null || true
    ENV_FILE="${ENV_FILE}" "${SCRIPT_DIR}/backup-db.sh"
    ;;

  db-restore)
    ensure_env
    if [[ $# -lt 1 ]]; then
      echo "Usage: ${0##*/} db-restore <path.sql[.gz]|--latest>" >&2
      exit 1
    fi
    chmod +x "${SCRIPT_DIR}/restore-db.sh" "${SCRIPT_DIR}/lib.sh" 2>/dev/null || true
    ENV_FILE="${ENV_FILE}" FORCE="${FORCE:-}" "${SCRIPT_DIR}/restore-db.sh" "$1"
    ;;

  *)
    echo "Unknown command: ${CMD}" >&2
    echo "" >&2
    usage >&2
    exit 1
    ;;
esac
