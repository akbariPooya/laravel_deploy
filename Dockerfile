# syntax=docker/dockerfile:1.7

ARG PHP_IMAGE=php:8.3.36-fpm-alpine
ARG COMPOSER_IMAGE=composer:2
ARG NODE_IMAGE=node:20-alpine
ARG APP_UID=1000
ARG APP_GID=1000
# Folder name of this module under the project root (docker → laravel_deploy, etc.)
ARG DEPLOY_DIR=laravel_deploy
# Keep low on small VPS to avoid OOM / SSH drops during build
ARG PHP_EXT_JOBS=2

############################################
# Composer dependencies (cached layer)
############################################
FROM ${COMPOSER_IMAGE} AS vendor

WORKDIR /app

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
# COPY app ./app
# COPY bootstrap ./bootstrap
# COPY config ./config
# COPY database ./database
# COPY lang ./lang
# COPY routes ./routes
# COPY resources ./resources
# COPY public ./public
# COPY artisan ./
# COPY .env.example ./

# package:discover needs cache dirs + a temporary .env; remove .env afterwards so
# runtime uses only real environment variables from Compose (not an empty baked APP_KEY).
RUN cp .env.example .env \
    && mkdir -p \
        bootstrap/cache \
        storage/app/public \
        storage/framework/cache/data \
        storage/framework/sessions \
        storage/framework/views \
        storage/logs \
    && composer dump-autoload --optimize --classmap-authoritative --no-dev --no-interaction \
    && rm -f .env

############################################
# Frontend assets
############################################
FROM ${NODE_IMAGE} AS frontend

WORKDIR /app

# Cap Node heap so Vite/npm do not OOM small production VPS hosts.
ENV NODE_OPTIONS=--max-old-space-size=768

COPY package.json package-lock.json ./

RUN --mount=type=cache,target=/root/.npm \
    npm ci --no-audit --no-fund

# Project-specific Vite/Tailwind configs (*.config.js covers vite/postcss/tailwind/admin-*)
COPY *.config.js ./
COPY resources ./resources
COPY public ./public

RUN npm run build

############################################
# PHP base with extensions (shared)
############################################
FROM ${PHP_IMAGE} AS php_base

ARG APP_UID
ARG APP_GID
ARG DEPLOY_DIR=laravel_deploy
ARG PHP_EXT_JOBS=2

RUN apk add --no-cache \
        icu-libs \
        libjpeg-turbo \
        libpng \
        libwebp \
        freetype \
        libzip \
        oniguruma \
        linux-headers \
    && apk add --no-cache --virtual .build-deps \
        $PHPIZE_DEPS \
        icu-dev \
        libjpeg-turbo-dev \
        libpng-dev \
        libwebp-dev \
        freetype-dev \
        libzip-dev \
        oniguruma-dev \
    && docker-php-ext-configure gd --with-freetype --with-jpeg --with-webp \
    && docker-php-ext-install -j"${PHP_EXT_JOBS}" \
        pdo_mysql \
        mbstring \
        exif \
        pcntl \
        bcmath \
        gd \
        sockets \
        intl \
        zip \
        opcache \
    && pecl install redis \
    && docker-php-ext-enable redis \
    && apk del .build-deps \
    && rm -rf /tmp/pear /var/cache/apk/*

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

# Needed for `php artisan about` and occasional ops; not used at request time.
COPY --from=composer:2 /usr/bin/composer /usr/bin/composer

COPY --from=vendor --chown=app:app /app /var/www
COPY --from=frontend --chown=app:app /app/public/build /var/www/public/build

RUN mkdir -p \
        storage/app/public \
        storage/framework/cache \
        storage/framework/sessions \
        storage/framework/views \
        storage/logs \
        bootstrap/cache \
    && chown -R app:app storage bootstrap/cache \
    && chmod -R ug+rwx storage bootstrap/cache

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

COPY --from=vendor /app/public /var/www/public
COPY --from=frontend /app/public/build /var/www/public/build

EXPOSE 80 443

############################################
# Development image
############################################
FROM php_base AS development

ARG DEPLOY_DIR=laravel_deploy

ENV APP_ENV=local \
    APP_DEBUG=true

COPY --from=composer:2 /usr/bin/composer /usr/bin/composer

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
