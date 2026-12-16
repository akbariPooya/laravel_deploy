#!/usr/bin/env bash
# Development stack helper.
#
#   ./scripts/dev.sh up
#   ./scripts/dev.sh logs app
#   ./scripts/dev.sh artisan migrate
#   ./scripts/dev.sh vite

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export STACK_ENV=dev
export SSL=0
exec "${SCRIPT_DIR}/stack.sh" "$@"
