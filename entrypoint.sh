#!/bin/sh
set -e

mkdir -p \
  /var/www/storage/app/public \
  /var/www/storage/framework/cache/data \
  /var/www/storage/framework/sessions \
  /var/www/storage/framework/views \
  /var/www/storage/logs \
  /var/www/bootstrap/cache

if [ "$(id -u)" -eq 0 ]; then
  chown -R app:app /var/www/storage /var/www/bootstrap/cache
  chmod -R ug+rwx /var/www/storage /var/www/bootstrap/cache
fi

# Read KEY=value from a dotenv file (last match wins).
read_dotenv_value() {
  key="$1"
  file="$2"
  line=""
  value=""

  [ -f "$file" ] || return 0

  line="$(grep -E "^[[:space:]]*${key}=" "$file" | tail -n 1 || true)"
  [ -n "$line" ] || return 0

  value="${line#*=}"
  value="$(printf '%s' "$value" | tr -d '\r')"

  case "$value" in
    \"*\")
      value="${value#\"}"
      value="${value%\"}"
      ;;
    \'*\')
      value="${value#\'}"
      value="${value%\'}"
      ;;
  esac

  printf '%s' "$value"
}

# Prefer a non-empty runtime override, otherwise use the APP_KEY baked into the image.
if [ -z "${APP_KEY:-}" ]; then
  APP_KEY="$(read_dotenv_value APP_KEY /var/www/.env)"
fi

if [ -z "${APP_KEY:-}" ]; then
  echo "ERROR: APP_KEY is missing from the image .env." >&2
  echo "Rebuild the production image so APP_KEY is generated at build time." >&2
  exit 1
fi

export APP_KEY

# Build a runtime .env from container environment for artisan/debug.
# APP_KEY comes from the image unless Compose/host env provides a non-empty override.
umask 077
{
  echo "APP_NAME=${APP_NAME:-Laravel}"
  echo "APP_ENV=${APP_ENV:-production}"
  echo "APP_KEY=${APP_KEY}"
  echo "APP_DEBUG=${APP_DEBUG:-false}"
  echo "APP_URL=${APP_URL:-http://localhost}"
  echo "URL_SCHEMA=${URL_SCHEMA:-http}"
  echo "APP_LOCALE=${APP_LOCALE:-en}"
  echo "APP_FALLBACK_LOCALE=${APP_FALLBACK_LOCALE:-en}"
  echo "DB_CONNECTION=${DB_CONNECTION:-mysql}"
  echo "DB_HOST=${DB_HOST:-db}"
  echo "DB_PORT=${DB_PORT:-3306}"
  echo "DB_DATABASE=${DB_DATABASE:-}"
  echo "DB_USERNAME=${DB_USERNAME:-}"
  echo "DB_PASSWORD=${DB_PASSWORD:-}"
  echo "REDIS_CLIENT=${REDIS_CLIENT:-predis}"
  echo "REDIS_HOST=${REDIS_HOST:-redis}"
  echo "REDIS_PASSWORD=${REDIS_PASSWORD:-}"
  echo "REDIS_PORT=${REDIS_PORT:-6379}"
  echo "CACHE_STORE=${CACHE_STORE:-database}"
  echo "QUEUE_CONNECTION=${QUEUE_CONNECTION:-redis}"
  echo "SESSION_DRIVER=${SESSION_DRIVER:-database}"
  echo "LOG_CHANNEL=${LOG_CHANNEL:-stack}"
  echo "LOG_LEVEL=${LOG_LEVEL:-error}"
} > /var/www/.env

if [ "$(id -u)" -eq 0 ]; then
  chown app:app /var/www/.env
fi
chmod 600 /var/www/.env

# Named storage volume starts empty; ensure package discovery cache exists.
if [ ! -f /var/www/bootstrap/cache/packages.php ]; then
  php artisan package:discover --ansi --no-interaction 2>/dev/null || true
fi

exec docker-php-entrypoint "$@"
