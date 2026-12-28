#!/usr/bin/env bash
# Shared helpers for laravel_deploy/scripts (project-agnostic).

: "${SCRIPT_DIR:?SCRIPT_DIR must be set by the caller}"

DOCKER_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
PROJECT_ROOT="$(cd "${DOCKER_DIR}/.." && pwd)"

# Module folder name under project root (e.g. laravel_deploy). Used by compose build paths.
DEPLOY_DIR="${DEPLOY_DIR:-$(basename "${DOCKER_DIR}")}"
export DEPLOY_DIR

# Prefer this module's .env; allow override via ENV_FILE.
ENV_FILE="${ENV_FILE:-${DOCKER_DIR}/.env}"
BACKUP_DIR="${BACKUP_DIR:-${DOCKER_DIR}/backups/db}"
DB_SERVICE="${DB_SERVICE:-db}"

# Fail fast if compose/Dockerfile still reference the old `docker/` folder name.
ensure_deploy_paths() {
  local compose_main="${DOCKER_DIR}/docker-compose.yml"
  local dockerfile="${DOCKER_DIR}/Dockerfile"

  if [[ -f "${compose_main}" ]] && grep -qE 'dockerfile:[[:space:]]*docker/Dockerfile' "${compose_main}"; then
    echo "Error: ${compose_main} still points to docker/Dockerfile" >&2
    echo "Module folder is '${DEPLOY_DIR}'. Sync latest files, or run:" >&2
    echo "  sed -i 's|dockerfile: docker/Dockerfile|dockerfile: ${DEPLOY_DIR}/Dockerfile|g' ${DOCKER_DIR}/docker-compose*.yml" >&2
    echo "  sed -i 's|COPY docker/|COPY ${DEPLOY_DIR}/|g' ${DOCKER_DIR}/Dockerfile" >&2
    exit 1
  fi

  if [[ ! -f "${PROJECT_ROOT}/${DEPLOY_DIR}/Dockerfile" ]]; then
    echo "Error: Dockerfile not found at ${PROJECT_ROOT}/${DEPLOY_DIR}/Dockerfile" >&2
    echo "Check DEPLOY_DIR (currently '${DEPLOY_DIR}')." >&2
    exit 1
  fi

  if [[ -f "${dockerfile}" ]] && grep -qE 'COPY[[:space:]]+docker/' "${dockerfile}"; then
    echo "Error: Dockerfile still has COPY docker/... paths" >&2
    echo "  sed -i 's|COPY docker/|COPY ${DEPLOY_DIR}/|g' ${dockerfile}" >&2
    exit 1
  fi
}

env_get() {
  local key="$1"
  local file="${2:-${ENV_FILE}}"
  local line value

  [[ -f "${file}" ]] || return 0

  line="$(grep -E "^[[:space:]]*${key}=" "${file}" | tail -n1 || true)"
  [[ -z "${line}" ]] && return 0

  value="${line#*=}"
  value="${value//$'\r'/}"
  value="${value#"${value%%[![:space:]]*}"}"
  value="${value%"${value##*[![:space:]]}"}"

  if [[ "${value}" =~ ^\"(.*)\"$ ]]; then
    value="${BASH_REMATCH[1]}"
  elif [[ "${value}" =~ ^\'(.*)\'$ ]]; then
    value="${BASH_REMATCH[1]}"
  fi

  printf '%s' "${value}"
}

# Merge: laravel_deploy/.env wins over optional ../.env for the same key.
env_get_any() {
  local key="$1"
  local value

  value="$(env_get "${key}" "${ENV_FILE}")"
  if [[ -z "${value}" && -f "${PROJECT_ROOT}/.env" ]]; then
    value="$(env_get "${key}" "${PROJECT_ROOT}/.env")"
  fi
  printf '%s' "${value}"
}

require_env_file() {
  if [[ ! -f "${ENV_FILE}" ]]; then
    echo "Error: env file not found: ${ENV_FILE}" >&2
    echo "Run: cp \"${DOCKER_DIR}/.env.example\" \"${ENV_FILE}\"" >&2
    exit 1
  fi
}

# Create .env from example when missing; validate deploy paths after rename.
ensure_env() {
  if [[ ! -f "${ENV_FILE}" ]]; then
    cp "${DOCKER_DIR}/.env.example" "${ENV_FILE}"
    echo "Created ${ENV_FILE} from example — edit COMPOSE_PROJECT_NAME / DB_* / SSL_*"
  fi
  # Keep DEPLOY_DIR in .env in sync with actual folder name (compose interpolation).
  if grep -qE '^[[:space:]]*DEPLOY_DIR=' "${ENV_FILE}" 2>/dev/null; then
    sed -i.bak "s|^[[:space:]]*DEPLOY_DIR=.*|DEPLOY_DIR=${DEPLOY_DIR}|" "${ENV_FILE}" && rm -f "${ENV_FILE}.bak"
  else
    printf '\nDEPLOY_DIR=%s\n' "${DEPLOY_DIR}" >> "${ENV_FILE}"
  fi
  if ! grep -qE '^[[:space:]]*LARAVEL_URL_SCHEMA=' "${ENV_FILE}" 2>/dev/null; then
    printf '\nLARAVEL_URL_SCHEMA=http\n' >> "${ENV_FILE}"
  fi
  ensure_deploy_paths
  ensure_dockerignore
}

# BuildKit reads laravel_deploy/Dockerfile.dockerignore. Classic builder only
# reads <project>/.dockerignore, and a missing file copies public/hot into the
# image so production HTML points CSS/JS at the Vite dev server.
ensure_dockerignore() {
  local root_ignore="${PROJECT_ROOT}/.dockerignore"
  local module_ignore="${DOCKER_DIR}/Dockerfile.dockerignore"

  if [[ ! -f "${module_ignore}" ]]; then
    return 0
  fi

  if [[ ! -f "${root_ignore}" ]]; then
    cp "${module_ignore}" "${root_ignore}"
    echo "Created ${root_ignore} from ${module_ignore}"
  fi
}

# STACK_ENV=dev|prod  SSL=0|1
STACK_ENV="${STACK_ENV:-dev}"
SSL="${SSL:-0}"

require_ssl_env() {
  local domain email
  domain="$(env_get SSL_DOMAIN)"
  email="$(env_get SSL_EMAIL)"
  if [[ -z "${domain}" ]]; then
    echo "Error: Set SSL_DOMAIN in ${ENV_FILE}" >&2
    exit 1
  fi
  if [[ -z "${email}" ]]; then
    echo "Error: Set SSL_EMAIL in ${ENV_FILE}" >&2
    exit 1
  fi
}

# Compose --env-file list: project root .env (optional APP_KEY override, …) then module .env (ports, DB_*).
compose_env_files() {
  local -a out=()
  if [[ -f "${PROJECT_ROOT}/.env" ]]; then
    out+=(--env-file "${PROJECT_ROOT}/.env")
  fi
  out+=(--env-file "${ENV_FILE}")
  printf '%s\n' "${out[@]}"
}

# Compose with the right override files for the active stack.
# Usage: dc <compose args...>
dc() {
  local -a files=(
    -f "${DOCKER_DIR}/docker-compose.yml"
  )
  local -a env_files=()

  if [[ "${STACK_ENV}" == "dev" ]]; then
    files+=(-f "${DOCKER_DIR}/docker-compose.dev.yml")
  fi

  if [[ "${SSL}" == "1" ]]; then
    if [[ "${STACK_ENV}" != "prod" ]]; then
      echo "Error: SSL=1 is only supported with STACK_ENV=prod" >&2
      exit 1
    fi
    files+=(-f "${DOCKER_DIR}/docker-compose.ssl.yml")
  fi

  mapfile -t env_files < <(compose_env_files)
  docker compose "${files[@]}" "${env_files[@]}" "$@"
}

# Production-only compose (backup/restore; project name still comes from env-file).
compose() {
  local -a env_files=()
  mapfile -t env_files < <(compose_env_files)
  docker compose \
    -f "${DOCKER_DIR}/docker-compose.yml" \
    "${env_files[@]}" \
    "$@"
}

require_db_service() {
  local cid
  cid="$(compose ps -q "${DB_SERVICE}" 2>/dev/null || true)"
  if [[ -z "${cid}" ]]; then
    echo "Error: compose service '${DB_SERVICE}' is not running." >&2
    echo "Start the stack first (e.g. make up)." >&2
    exit 1
  fi
}

load_db_credentials() {
  DB_DATABASE="$(env_get_any DB_DATABASE)"
  DUMP_USER="${DB_BACKUP_USER:-root}"
  # Only needed when DUMP_USER is not root (root uses MYSQL_ROOT_PASSWORD inside the db container).
  DUMP_PASSWORD="${DB_BACKUP_PASSWORD:-$(env_get_any DB_PASSWORD)}"

  DB_DATABASE="${DB_DATABASE:?DB_DATABASE is not set in ${ENV_FILE} (or ../.env)}"

  if [[ "${DUMP_USER}" != "root" && -z "${DUMP_PASSWORD}" ]]; then
    echo "Error: DB_BACKUP_PASSWORD / DB_PASSWORD is empty for user '${DUMP_USER}'." >&2
    exit 1
  fi
}

# Run a client inside the `db` service.
# Root uses the container's own MYSQL_ROOT_PASSWORD over the local socket
# (no dependency on phpMyAdmin / root@'%' TCP accounts).
db_client() {
  local client="$1"
  shift

  if [[ "${DUMP_USER}" == "root" ]]; then
    compose exec -T "${DB_SERVICE}" \
      sh -ec "exec ${client} -uroot -p\"\$MYSQL_ROOT_PASSWORD\" --default-character-set=utf8mb4 \"\$@\"" \
      _ "$@"
  else
    compose exec -T \
      -e "MYSQL_PWD=${DUMP_PASSWORD}" \
      "${DB_SERVICE}" \
      "${client}" -u"${DUMP_USER}" --default-character-set=utf8mb4 "$@"
  fi
}
