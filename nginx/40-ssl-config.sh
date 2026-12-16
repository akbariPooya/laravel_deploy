#!/bin/sh
# Runs from nginx image /docker-entrypoint.d/
# Selects HTTP-only or SSL vhost. Watches cert changes and reloads nginx.
set -e

SSL_DOMAIN="${SSL_DOMAIN:-}"
SSL_ENABLED="${SSL_ENABLED:-0}"
CERT_PATH="/etc/letsencrypt/live/${SSL_DOMAIN}/fullchain.pem"
CONF_DST="/etc/nginx/conf.d/default.conf"
HTTP_SRC="/etc/nginx/templates/http.conf"
SSL_SRC="/etc/nginx/templates/ssl.conf"

render_ssl_conf() {
  # Replace ${SSL_DOMAIN} placeholders (no envsubst dependency).
  sed "s/\${SSL_DOMAIN}/${SSL_DOMAIN}/g" "${SSL_SRC}" > "${CONF_DST}"
}

install_http_conf() {
  cp "${HTTP_SRC}" "${CONF_DST}"
}

mkdir -p /var/www/certbot

if [ "${SSL_ENABLED}" = "1" ] && [ -n "${SSL_DOMAIN}" ] && [ -f "${CERT_PATH}" ]; then
  echo "[nginx-ssl] certificate found for ${SSL_DOMAIN} — enabling HTTPS"
  render_ssl_conf
else
  if [ "${SSL_ENABLED}" = "1" ]; then
    echo "[nginx-ssl] SSL enabled but cert missing — serving HTTP + ACME until certbot finishes"
  fi
  install_http_conf
fi

# Background: switch to SSL after first issue / reload after renew.
(
  last_mtime=""
  while true; do
    sleep 60
    if [ "${SSL_ENABLED}" != "1" ] || [ -z "${SSL_DOMAIN}" ]; then
      continue
    fi
    if [ ! -f "${CERT_PATH}" ]; then
      continue
    fi
    mtime="$(stat -c %Y "${CERT_PATH}" 2>/dev/null || stat -f %m "${CERT_PATH}")"
    # First appearance of cert, or mtime changed after renew.
    if [ "${last_mtime}" != "${mtime}" ]; then
      render_ssl_conf
      if nginx -t 2>/dev/null; then
        nginx -s reload 2>/dev/null || true
        echo "[nginx-ssl] reloaded (cert mtime=${mtime})"
      fi
      last_mtime="${mtime}"
    fi
  done
) &
