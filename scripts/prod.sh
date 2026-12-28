#!/usr/bin/env bash
# Production stack helper.
#
#   ./scripts/prod.sh up
#   ./scripts/prod.sh up --ssl
#   ./scripts/prod.sh --ssl up
#   ./scripts/prod.sh artisan migrate --force
#   ./scripts/prod.sh logs nginx
#   FORCE=1 ./scripts/prod.sh db-restore --latest

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export STACK_ENV=prod
export SSL="${SSL:-0}"

args=()
for arg in "$@"; do
  case "${arg}" in
    --ssl) SSL=1 ;;
    *) args+=("${arg}") ;;
  esac
done
export SSL

exec "${SCRIPT_DIR}/stack.sh" "${args[@]}"
