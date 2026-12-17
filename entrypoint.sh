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

# Runtime must get APP_KEY from Compose env (not a baked .env file).
if [ -z "${APP_KEY}" ]; then
  echo "ERROR: APP_KEY is empty inside the container." >&2
  echo "Set APP_KEY in the project root .env (../.env), then recreate containers." >&2
  echo "  php artisan key:generate --show" >&2
  exit 1
fi

# Named storage volume starts empty; ensure package discovery cache exists.
if [ ! -f /var/www/bootstrap/cache/packages.php ]; then
  php artisan package:discover --ansi --no-interaction 2>/dev/null || true
fi

exec docker-php-entrypoint "$@"
