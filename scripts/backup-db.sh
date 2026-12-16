#!/usr/bin/env bash
set -euo pipefail

# Backup MySQL from the compose `db` service only (no phpMyAdmin needed).
#
#   ./laravel_deploy/scripts/backup-db.sh
#   RETENTION_DAYS=14 BACKUP_DIR=/path ./laravel_deploy/scripts/backup-db.sh
#   make db-backup

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
source "${SCRIPT_DIR}/lib.sh"

RETENTION_DAYS="${RETENTION_DAYS:-7}"
TIMESTAMP="$(date +%Y%m%d_%H%M%S)"

require_env_file
load_db_credentials
require_db_service

mkdir -p "${BACKUP_DIR}"
BACKUP_FILE="${BACKUP_DIR}/${DB_DATABASE}_${TIMESTAMP}.sql.gz"

echo "Backing up '${DB_DATABASE}' via compose service '${DB_SERVICE}' as '${DUMP_USER}'..."

set +e
db_client mysqldump \
  --single-transaction \
  --routines \
  --triggers \
  --events \
  --hex-blob \
  "${DB_DATABASE}" \
  | gzip -c > "${BACKUP_FILE}"
dump_status=${PIPESTATUS[0]}
set -e

if [[ "${dump_status}" -ne 0 ]]; then
  echo "Error: mysqldump failed (exit ${dump_status})." >&2
  rm -f "${BACKUP_FILE}"
  echo "Debug (uses MYSQL_ROOT_PASSWORD inside the db container):" >&2
  echo "  docker compose -f ${DOCKER_DIR}/docker-compose.yml --env-file ${ENV_FILE} exec ${DB_SERVICE} sh -c 'mysqldump -uroot -p\"\$MYSQL_ROOT_PASSWORD\" ${DB_DATABASE} | head'" >&2
  exit 1
fi

if [[ ! -s "${BACKUP_FILE}" ]]; then
  echo "Error: backup file is empty." >&2
  rm -f "${BACKUP_FILE}"
  exit 1
fi

SIZE="$(du -h "${BACKUP_FILE}" | cut -f1)"
echo "Backup saved: ${BACKUP_FILE} (${SIZE})"

find "${BACKUP_DIR}" -type f -name "${DB_DATABASE}_*.sql.gz" -mtime "+${RETENTION_DAYS}" -print -delete \
  | while read -r old; do
      echo "Removed old backup: ${old}"
    done

echo "Done."
