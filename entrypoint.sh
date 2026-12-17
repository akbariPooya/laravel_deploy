#!/bin/sh
set -e

mkdir -p \
  /var/www/storage/app/public \
  /var/www/storage/framework/cache/data \
  /var/www/storage/framework/sessions \
  /var/www/storage/framework/views \
  /var/www/storage/logs \
  /var/www/bootstrap/cache

chown -R app:app /var/www/storage /var/www/bootstrap/cache
chmod -R ug+rwx /var/www/storage /var/www/bootstrap/cache

# Runtime must get APP_KEY from Compose env (not a baked empty image .env).
if [ -z "${APP_KEY}" ]; then
  echo "ERROR: APP_KEY is empty inside the container." >&2
  echo "Set APP_KEY in the project root .env (../.env), then recreate containers." >&2
  echo "  php artisan key:generate --show" >&2
  exit 1
fi

# Build a runtime .env from container environment for artisan/debug.
# Do not bake secrets into the image; this file is created on each start.
umask 077
{
  echo "APP_NAME=${APP_NAME:-Laravel}"
  echo "APP_ENV=${APP_ENV:-production}"
  echo "APP_KEY=${APP_KEY}"
  echo "APP_DEBUG=${APP_DEBUG:-false}"
  echo "APP_URL=${APP_URL:-http://localhost}"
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
chown app:app /var/www/.env
chmod 600 /var/www/.env

# Named storage volume starts empty; ensure package discovery cache exists.
if [ ! -f /var/www/bootstrap/cache/packages.php ]; then
  php artisan package:discover --ansi --no-interaction 2>/dev/null || true
fi

exec docker-php-entrypoint "$@"
