# syntax=docker/dockerfile:1.7

ARG PHP_IMAGE=serversideup/php:8.3-fpm-alpine
ARG COMPOSER_IMAGE=composer:2
ARG NODE_IMAGE=node:20-alpine
ARG APP_UID=1000
ARG APP_GID=1000
# Folder name of this module under the project root (docker → laravel_deploy, etc.)
ARG DEPLOY_DIR=laravel_deploy

############################################
# Composer dependencies (cached layer)
############################################
FROM ${COMPOSER_IMAGE} AS vendor

ARG DEPLOY_DIR=laravel_deploy

WORKDIR /app

# Bake APP_KEY before COPY . so later source/composer layers keep the same key.
COPY ${DEPLOY_DIR}/generate-image-env.php /tmp/generate-image-env.php
COPY .env.example ./.env.example
RUN php /tmp/generate-image-env.php \
    && rm -f /tmp/generate-image-env.php

COPY composer.json composer.lock ./

ENV COMPOSER_ALLOW_SUPERUSER=1 \
    COMPOSER_CACHE_DIR=/tmp/cache

RUN --mount=type=cache,target=/tmp/cache \
    composer install \
        --no-dev \
        --no-scripts \
        --no-autoloader \
        --no-interaction \
        --prefer-dist \
        --ignore-platform-reqs

COPY . ./

# Host .env is dockerignored, so the baked file with APP_KEY stays in the image.
# public/hot would force @vite to the dev server (localhost:5173) in production.
RUN rm -f public/hot \
    && mkdir -p \
        bootstrap/cache \
        storage/app/public \
        storage/framework/cache/data \
        storage/framework/sessions \
        storage/framework/views \
        storage/logs \
    && composer dump-autoload --optimize --classmap-authoritative --no-dev --no-interaction \
    && test -f .env \
    && grep -Eq '^APP_KEY=base64:.+' .env

############################################
# Frontend assets
############################################
FROM ${NODE_IMAGE} AS frontend

WORKDIR /app

# Allow sufficient memory for Vite/Terser/Rollup chunks (increase to 1536 or 2048 if possible)
ENV NODE_OPTIONS=--max-old-space-size=1536

COPY package.json package-lock.json ./

RUN --mount=type=cache,target=/root/.npm \
    npm ci --no-audit --no-fund

# Full project source: Vite configs, Tailwind content paths, fonts, and Blade views.
COPY . ./

# Copy vendor views if Tailwind scans vendor packages (e.g. pagination, blade icons)
COPY --from=vendor /app/vendor ./vendor

# Drop stale/dev artifacts, then emit a production manifest Nginx and PHP both consume.
RUN rm -rf public/build public/hot \
    && npm run build \
    && test -f public/build/manifest.json


############################################
# PHP base (Fast pre-built image)
############################################
FROM ${PHP_IMAGE} AS php_base

ARG APP_UID
ARG APP_GID
ARG DEPLOY_DIR=laravel_deploy

USER root

RUN addgroup -g "${APP_GID}" -S app \
    && adduser -u "${APP_UID}" -S app -G app -h /var/www -s /sbin/nologin

WORKDIR /var/www

COPY ${DEPLOY_DIR}/php/www.conf /usr/local/etc/php-fpm.d/zz-www.conf
COPY ${DEPLOY_DIR}/php/php.ini /usr/local/etc/php/conf.d/zz-app.ini

############################################
# Production image
############################################
FROM php_base AS production

ARG DEPLOY_DIR=laravel_deploy

ENV APP_ENV=production \
    APP_DEBUG=false

COPY ${DEPLOY_DIR}/php/opcache.prod.ini /usr/local/etc/php/conf.d/zz-opcache.ini
COPY ${DEPLOY_DIR}/entrypoint.sh /usr/local/bin/app-entrypoint
RUN chmod +x /usr/local/bin/app-entrypoint

COPY --from=vendor --chown=app:app /app /var/www
COPY --from=frontend --chown=app:app /app/public/build /var/www/public/build

RUN rm -f /var/www/public/hot \
    && mkdir -p \
        storage/app/public \
        storage/framework/cache \
        storage/framework/sessions \
        storage/framework/views \
        storage/logs \
        bootstrap/cache \
    && chown -R app:app storage bootstrap/cache \
    && chmod -R ug+rwx storage bootstrap/cache \
    && test -f /var/www/.env \
    && grep -Eq '^APP_KEY=base64:.+' /var/www/.env \
    && test -f /var/www/public/build/manifest.json \
    && chown app:app /var/www/.env \
    && chmod 600 /var/www/.env

# FPM master stays root; pool workers run as `app` (www.conf).
# Named volumes for storage are chown'ed in entrypoint on boot.
ENTRYPOINT ["/usr/local/bin/app-entrypoint"]
EXPOSE 9000
CMD ["php-fpm", "-F"]

############################################
# Nginx with baked static assets (production)
############################################
FROM nginx:1.27-alpine AS nginx_production

ARG DEPLOY_DIR=laravel_deploy

RUN mkdir -p /var/www/certbot /etc/nginx/templates

COPY ${DEPLOY_DIR}/nginx/00-logging.conf /etc/nginx/conf.d/00-logging.conf
COPY ${DEPLOY_DIR}/nginx/app-locations.inc /etc/nginx/app-locations.inc
COPY ${DEPLOY_DIR}/nginx/http.conf /etc/nginx/templates/http.conf
COPY ${DEPLOY_DIR}/nginx/ssl.conf /etc/nginx/templates/ssl.conf
COPY ${DEPLOY_DIR}/nginx/http.conf /etc/nginx/conf.d/default.conf
COPY ${DEPLOY_DIR}/nginx/40-ssl-config.sh /docker-entrypoint.d/40-ssl-config.sh
RUN chmod +x /docker-entrypoint.d/40-ssl-config.sh

# Same public tree as the PHP image: vendor public files + the Vite manifest/assets.
COPY --from=production /var/www/public /var/www/public
RUN rm -f /var/www/public/hot \
    && test -f /var/www/public/index.php \
    && test -f /var/www/public/build/manifest.json

EXPOSE 80 443

############################################
# Development image
############################################
FROM php_base AS development

ARG DEPLOY_DIR=laravel_deploy

USER root

ENV APP_ENV=local \
    APP_DEBUG=true

RUN apk add --no-cache \
        bash \
        git \
        curl \
        shadow

COPY ${DEPLOY_DIR}/php/opcache.dev.ini /usr/local/etc/php/conf.d/zz-opcache.ini

RUN mkdir -p /var/www \
    && chown -R app:app /var/www

# FPM master stays root; pool workers run as `app` (see www.conf).
# Horizon / artisan containers override user to `app`.
EXPOSE 9000

CMD ["php-fpm", "-F"]
