#!/bin/sh
set -eu

DOMAIN="${SSL_DOMAIN:?SSL_DOMAIN is required}"
EMAIL="${SSL_EMAIL:?SSL_EMAIL is required}"
WEBROOT="${SSL_WEBROOT:-/var/www/certbot}"
CERT_PATH="/etc/letsencrypt/live/${DOMAIN}/fullchain.pem"
STAGING_FLAG=""

if [ "${SSL_STAGING:-0}" = "1" ]; then
  STAGING_FLAG="--staging"
  echo "[certbot] using Let's Encrypt staging"
fi

mkdir -p "${WEBROOT}"

# Wait until nginx is accepting ACME requests.
sleep 8

issue_if_needed() {
  if [ -f "${CERT_PATH}" ]; then
    echo "[certbot] certificate already exists for ${DOMAIN}"
    return 0
  fi

  echo "[certbot] requesting certificate for ${DOMAIN}..."
  certbot certonly \
    --webroot \
    -w "${WEBROOT}" \
    -d "${DOMAIN}" \
    --email "${EMAIL}" \
    --agree-tos \
    --no-eff-email \
    --non-interactive \
    --keep-until-expiring \
    ${STAGING_FLAG}
}

renew_loop() {
  echo "[certbot] renewal loop started (every 12h)"
  while true; do
    certbot renew \
      --webroot \
      -w "${WEBROOT}" \
      --non-interactive \
      --quiet \
      ${STAGING_FLAG} || true
    # Sleep 12h; wake early on TERM/INT for clean shutdown.
    sleep 12h &
    wait $! || true
  done
}

issue_if_needed
renew_loop
