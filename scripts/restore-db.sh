#!/usr/bin/env bash
set -euo pipefail

# Restore MySQL into the compose `db` service only (no phpMyAdmin needed).
#
#   ./laravel_deploy/scripts/restore-db.sh --latest
#   ./laravel_deploy/scripts/restore-db.sh laravel_deploy/backups/db/myapp_20260101_120000.sql.gz
#   FORCE=1 ./laravel_deploy/scripts/restore-db.sh --latest
#   make db-restore file=--latest

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
source "${SCRIPT_DIR}/lib.sh"

usage() {
  echo "Usage: $0 <backup.sql|backup.sql.gz|--latest>" >&2
  exit 1
}

if [[ $# -lt 1 ]]; then
  usage
fi

require_env_file
load_db_credentials
require_db_service

ARG="$1"
if [[ "${ARG}" == "--latest" ]]; then
  BACKUP_FILE="$(ls -1t "${BACKUP_DIR}/${DB_DATABASE}_"*.sql.gz "${BACKUP_DIR}/${DB_DATABASE}_"*.sql 2>/dev/null | head -n1 || true)"
  if [[ -z "${BACKUP_FILE}" ]]; then
    echo "Error: no backup found in ${BACKUP_DIR}" >&2
    exit 1
  fi
else
  BACKUP_FILE="${ARG}"
  if [[ ! "${BACKUP_FILE}" = /* ]]; then
    if [[ -f "${BACKUP_FILE}" ]]; then
      BACKUP_FILE="$(cd "$(dirname "${BACKUP_FILE}")" && pwd)/$(basename "${BACKUP_FILE}")"
    elif [[ -f "${PROJECT_ROOT}/${BACKUP_FILE}" ]]; then
      BACKUP_FILE="${PROJECT_ROOT}/${BACKUP_FILE}"
    elif [[ -f "${DOCKER_DIR}/${BACKUP_FILE}" ]]; then
      BACKUP_FILE="${DOCKER_DIR}/${BACKUP_FILE}"
    fi
  fi
fi

if [[ ! -f "${BACKUP_FILE}" ]]; then
  echo "Error: backup file not found: ${BACKUP_FILE}" >&2
  exit 1
fi

SIZE="$(du -h "${BACKUP_FILE}" | cut -f1)"
echo "This will REPLACE database '${DB_DATABASE}' with:"
echo "  ${BACKUP_FILE} (${SIZE})"

if [[ "${FORCE:-0}" != "1" ]]; then
  read -r -p "Type 'yes' to continue: " confirm
  if [[ "${confirm}" != "yes" ]]; then
    echo "Cancelled."
    exit 0
  fi
fi

echo "Restoring into '${DB_DATABASE}' on compose service '${DB_SERVICE}'..."

set +e
case "${BACKUP_FILE}" in
  *.sql.gz)
    gunzip -c "${BACKUP_FILE}" | db_client mysql "${DB_DATABASE}"
    ;;
  *.sql)
    db_client mysql "${DB_DATABASE}" < "${BACKUP_FILE}"
    ;;
  *)
    echo "Error: unsupported file type (use .sql or .sql.gz)" >&2
    exit 1
    ;;
esac
restore_status=$?
set -e

if [[ "${restore_status}" -ne 0 ]]; then
  echo "Error: restore failed (exit ${restore_status})." >&2
  exit 1
fi

echo "Restore completed."
