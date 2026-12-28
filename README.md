# Docker Module — Laravel

ماژول خودکفا برای اجرای پروژه‌های Laravel با Docker.  
قابل کپی به هر پروژهٔ Laravel دیگر؛ وابستگی به نام یا ساختار خاص Waaw Shop ندارد.

| مورد | مقدار |
|---|---|
| PHP | `php:8.3.36-fpm-alpine` |
| وب‌سرور | Nginx 1.27 Alpine |
| دیتابیس | MySQL 8.4 |
| صف / کش | Redis 7 Alpine |
| صف worker | Laravel Horizon |
| زمان‌بند | `php artisan schedule:work` |
| SSL (اختیاری) | Let's Encrypt + Certbot (تمدید خودکار) |

---

## فهرست

1. [پیش‌نیازها](#1-پیش‌نیازها)
2. [ساختار پوشه](#2-ساختار-پوشه)
3. [شروع سریع](#3-شروع-سریع)
4. [محیط Development](#4-محیط-development)
5. [محیط Production](#5-محیط-production)
6. [SSL اختیاری (Let's Encrypt)](#6-ssl-اختیاری-lets-encrypt)
7. [متغیرهای محیطی](#7-متغیرهای-محیطی)
8. [سرویس‌ها و شبکه](#8-سرویسها-و-شبکه)
9. [Makefile](#9-makefile)
10. [Backup و Restore دیتابیس](#10-backup-و-restore-دیتابیس)
11. [معماری Image (Dockerfile)](#11-معماری-image-dockerfile)
12. [امنیت](#12-امنیت)
13. [استفاده در پروژهٔ Laravel دیگر](#13-استفاده-در-پروژهٔ-laravel-دیگر)
14. [عیب‌یابی](#14-عیبیابی)

---

## 1. پیش‌نیازها

- Docker Engine + Docker Compose v2
- Make (برای دستورات کوتاه؛ اختیاری)
- در production با SSL: دامنه با DNS اشاره‌شده به سرور و پورت‌های `80` / `443` باز

توصیه: BuildKit فعال باشد (پیش‌فرض Dockerهای جدید).

```bash
export DOCKER_BUILDKIT=1
```

---

## 2. ساختار پوشه

```
laravel_deploy/
├── Makefile                     # رابط راحت: up / migrate / db-backup / …
├── Dockerfile                   # multi-stage: vendor, frontend, production, development, nginx
├── Dockerfile.dockerignore      # ignore واقعی BuildKit (context = ریشهٔ پروژه)
├── .dockerignore                # مرجع هم‌سان با بالا
├── .env.example                 # فقط متغیرهای infra
├── .env                         # محلی (gitignore) — از .env.example کپی شود
├── docker-compose.yml           # production (سخت‌سازی‌شده)
├── docker-compose.dev.yml       # override توسعه
├── docker-compose.ssl.yml       # override اختیاری SSL
├── entrypoint.sh                # آماده‌سازی storage و `.env` در app (prod)
├── generate-image-env.php       # نوشتن APP_KEY داخل image هنگام بیلد
├── README.md
│
├── php/
│   ├── www.conf                 # PHP-FPM pool (کاربر app)
│   ├── php.ini                  # تنظیمات production
│   ├── php.dev.ini              # تنظیمات develop
│   ├── opcache.prod.ini
│   ├── opcache.dev.ini
│   └── opcache.ini              # آرشیو / سازگاری
│
├── nginx/
│   ├── 00-logging.conf          # لاگ JSON
│   ├── app-locations.inc        # locationهای مشترک Laravel
│   ├── http.conf                # حالت فقط HTTP (+ ACME)
│   ├── ssl.conf                 # HTTP→HTTPS + TLS
│   ├── nginx.conf               # bind-mount در develop (= HTTP)
│   └── 40-ssl-config.sh         # انتخاب کانفیگ + reload بعد از cert
│
├── mysql/
│   ├── my.cnf                   # production
│   └── my.dev.cnf               # develop
│
├── scripts/
│   ├── lib.sh                   # مشترک compose / backup / restore
│   ├── stack.sh                 # CLI مشترک (ENV + SSL)
│   ├── dev.sh                   # میانبر توسعه
│   ├── prod.sh                  # میانبر پروداکشن (+ --ssl)
│   ├── backup-db.sh
│   ├── restore-db.sh
│   └── certbot-loop.sh          # صدور اولیه + renew هر ۱۲ ساعت
│
└── backups/                     # خروجی mysqldump (gitignore)
    └── db/
```

---

## 3. شروع سریع

از **ریشهٔ پروژه**:

```bash
# 1) ساخت laravel_deploy/.env
make env

# 2) ویرایش laravel_deploy/.env
#    COMPOSE_PROJECT_NAME، DB_*، REDIS_PASSWORD، و در صورت نیاز SSL_*

# 3) هم‌خوان کردن .env لاراول (ریشهٔ پروژه)
#    DB_HOST=db
#    REDIS_HOST=redis
#    REDIS_PASSWORD=<همان مقدار laravel_deploy/.env>
#    DB_DATABASE / DB_USERNAME / DB_PASSWORD مطابق laravel_deploy/.env

# 4) اجرا
make up                  # develop
# یا
make up ENV=prod         # production بدون SSL
# یا
make up ENV=prod SSL=1   # production + Let's Encrypt

# معادل بدون Make:
./scripts/dev.sh up
./scripts/prod.sh up
./scripts/prod.sh up --ssl
```

بعد از بالا آمدن (نمونهٔ develop):

```bash
make composer cmd="install"
make artisan cmd="key:generate"
make migrate
make storage-link
```

---

## 4. محیط Development

```bash
make up
# یا بدون Make:
./scripts/dev.sh up

# معادل خام Compose:
# docker compose -f laravel_deploy/docker-compose.yml \
#   -f laravel_deploy/docker-compose.dev.yml \
#   --env-file laravel_deploy/.env up -d --build
```

### رفتار develop

| مورد | توضیح |
|---|---|
| سورس | bind-mount کل پروژه روی `/var/www` |
| Image | target `development` (+ Composer داخل image) |
| پورت وب | پیش‌فرض `8080` (`HTTP_PORT`) |
| MySQL / Redis | روی host publish می‌شوند |
| Opcache | `validate_timestamps=1` |
| PHP | `display_errors=On`، memory بالاتر |

### Vite

روی host (پیشنهادی):

```bash
npm install
npm run dev
```

یا داخل Docker:

```bash
make vite
# یا: docker compose ... --profile frontend up -d vite
```

### دستورات روزمره

```bash
make shell
make artisan cmd="route:list"
make composer cmd="dump-autoload"
make logs s=app
make down

# یا:
./scripts/dev.sh shell
./scripts/dev.sh artisan route:list
./scripts/dev.sh composer dump-autoload
./scripts/dev.sh logs app
./scripts/dev.sh down
```

> **هشدار:** `docker-compose.dev.yml` را روی سرور production اجرا نکنید (پورت DB/Redis و bind-mount سورس).

---

## 5. محیط Production

```bash
make up ENV=prod
# یا:
./scripts/prod.sh up
./scripts/prod.sh up --ssl
```

### چک‌لیست قبل از deploy

1. رمزهای قوی یکتا برای `DB_PASSWORD`، `DB_ROOT_PASSWORD`، `REDIS_PASSWORD`
2. همان مقادیر در `.env` لاراول (`DB_HOST=db`، `REDIS_HOST=redis`، `REDIS_PASSWORD=...`)
3. `APP_DEBUG=false`، `APP_ENV=production` — `APP_KEY` هنگام بیلد image پروداکشن داخل `/var/www/.env` نوشته می‌شود
4. `LARAVEL_URL_SCHEMA=http` برای `make up ENV=prod` (پیش‌فرض). اگر TLS روی پروکسی host تمام می‌شود: `LARAVEL_URL_SCHEMA=https` و `APP_URL=https://your-domain`
5. در صورت SSL داخلی: `make up ENV=prod SSL=1` تا اسکیمای URL روی https برود
6. فقط `docker-compose.yml` (و در صورت نیاز `docker-compose.ssl.yml`) — **بدون** dev override
7. ترجیحاً پشت reverse proxy: `HTTP_BIND=127.0.0.1`

### سرویس‌های production

| سرویس | نقش |
|---|---|
| `app` | PHP-FPM |
| `nginx` | وب‌سرور + استاتیک build‌شده |
| `horizon` | صف |
| `scheduler` | cron لاراول |
| `db` | MySQL |
| `redis` | Redis (با پسورد اجباری) |
| `certbot` | فقط وقتی `SSL=1` |

### بعد از deploy

```bash
make ENV=prod artisan cmd="migrate --force"
make ENV=prod storage-link
make ENV=prod optimize

# یا:
./scripts/prod.sh artisan migrate --force
./scripts/prod.sh storage-link
./scripts/prod.sh optimize
```

---

## 6. SSL اختیاری (Let's Encrypt)

SSL **پیش‌فرض خاموش** است. فعال‌سازی با فایل override جدا و Certbot.

### پیش‌نیاز

- رکورد DNS `A` / `AAAA` دامنه → IP سرور
- پورت‌های `80` و `443` از اینترنت به همین host برسند
- در `laravel_deploy/.env`:

```env
SSL_DOMAIN=example.com
SSL_EMAIL=admin@example.com
HTTPS_PORT=443
# SSL_STAGING=1   # فقط برای تست (staging)
```

### اجرا

```bash
make up ENV=prod SSL=1
```

معادل Compose:

```bash
docker compose \
  -f laravel_deploy/docker-compose.yml \
  -f laravel_deploy/docker-compose.ssl.yml \
  --env-file laravel_deploy/.env \
  up -d --build
```

### جریان کار

1. Nginx اول با HTTP بالا می‌آید و مسیر `/.well-known/acme-challenge/` را سرو می‌کند.
2. سرویس `certbot` گواهی را با HTTP-01 می‌گیرد.
3. اسکریپت nginx کانفیگ HTTPS را فعال و reload می‌کند.
4. از آن به بعد HTTP → HTTPS ریدایرکت می‌شود.
5. هر **۱۲ ساعت** `certbot renew` اجرا می‌شود؛ بعد از تمدید موفق، nginx دوباره reload می‌شود.

### مانیتورینگ SSL

```bash
make ENV=prod SSL=1 ssl-logs
make ENV=prod SSL=1 logs s=nginx
```

### تست بدون rate-limit واقعی

```env
SSL_STAGING=1
```

سپس همان `make up ENV=prod SSL=1`.  
قبل از production واقعی، volumeهای certbot staging را پاک کنید یا پروژهٔ compose تازه بسازید تا گواهی production صادر شود.

### جایگزین: TLS روی proxy بیرونی

اگر SSL را روی Cloudflare / Nginx host / Traefik تمام می‌کنید:

```env
HTTP_BIND=127.0.0.1
HTTP_PORT=80
```

و **بدون** `SSL=1` اجرا کنید.

---

## 7. متغیرهای محیطی

منبع اصلی infra: **`laravel_deploy/.env`** (از `.env.example` کپی شود).  
اسرار اپ لاراول: **`.env` ریشهٔ پروژه** (اختیاری لود می‌شود؛ `laravel_deploy/.env` روی آن override می‌کند).  
`APP_KEY` پروداکشن در بیلد image ساخته و داخل فایل `.env` همان image ذخیره می‌شود. اگر در `.env` ریشه مقدار غیرخالی باشد، همان مقدار runtime اولویت دارد.

### پروژه و image

| متغیر | پیش‌فرض | توضیح |
|---|---|---|
| `COMPOSE_PROJECT_NAME` | `waawshop` | نام پروژه Compose / پیشوند image و volume |
| `APP_UID` / `APP_GID` | `1000` | UID/GID کاربر `app` داخل کانتینر |
| `APP_IMAGE_TAG` | `latest` | تگ image پروداکشن |

### پورت‌ها

| متغیر | پیش‌فرض | توضیح |
|---|---|---|
| `HTTP_BIND` | `0.0.0.0` | آدرس bind روی host؛ پشت proxy: `127.0.0.1` |
| `HTTP_PORT` | `80` (prod) / `8080` (dev) | پورت HTTP |
| `HTTPS_PORT` | `443` | فقط با `SSL=1` |
| `LARAVEL_URL_SCHEMA` | `http` | اسکیمای لینک CSS/JS؛ برای `ENV=prod` بدون TLS باید `http` باشد. پشت پروکسی HTTPS مقدار `https` |
| `DB_PUBLISH_PORT` | `3306` | فقط develop |
| `REDIS_PUBLISH_PORT` | `6379` | فقط develop |
| `VITE_PORT` | `5173` | پروفایل `frontend` |

### MySQL

| متغیر | توضیح |
|---|---|
| `DB_DATABASE` | نام دیتابیس |
| `DB_USERNAME` / `DB_PASSWORD` | کاربر اپ |
| `DB_ROOT_PASSWORD` | root داخل کانتینر MySQL |

باید با `.env` لاراول هم‌خوان باشند (`DB_HOST=db`).

### Redis

| متغیر | توضیح |
|---|---|
| `REDIS_PASSWORD` | **اجباری در production**؛ در لاراول هم همین مقدار |

### SSL

| متغیر | توضیح |
|---|---|
| `SSL_DOMAIN` | دامنهٔ گواهی (الزامی وقتی `SSL=1`) |
| `SSL_EMAIL` | ایمیل ثبت Let's Encrypt |
| `SSL_STAGING` | `1` = سرور staging |

### Backup (اختیاری)

| متغیر | پیش‌فرض | توضیح |
|---|---|---|
| `BACKUP_DIR` | `laravel_deploy/backups/db` | مسیر خروجی |
| `RETENTION_DAYS` | `7` | حذف بکاپ‌های قدیمی‌تر |
| `DB_BACKUP_USER` | `root` | کاربر dump |
| `DB_BACKUP_PASSWORD` | — | فقط اگر کاربر غیر root باشد |

---

## 8. سرویس‌ها و شبکه

### شبکه‌ها (production)

```
┌──────────── frontend ────────────┐
│  nginx  ←→  app (PHP-FPM :9000)  │
└───────────────┬──────────────────┘
                │ app در هر دو شبکه است
┌───────────────┴── backend ───────┐
│  app / horizon / scheduler        │
│       ↕              ↕            │
│      db            redis          │
└───────────────────────────────────┘
```

- Nginx به MySQL/Redis **دسترسی ندارد**.
- Horizon و Scheduler فقط روی `backend` هستند.

### Volumeها

| Volume | سرویس | کاربرد |
|---|---|---|
| `dbdata` | db | داده MySQL |
| `redisdata` | redis | AOF Redis |
| `app_storage` | app, horizon, scheduler, nginx(ro) | `storage/` |
| `app_bootstrap_cache` | app, horizon, scheduler | `bootstrap/cache` |
| `certbot_www` / `certbot_certs` | nginx, certbot | فقط با SSL |

---

## 9. Makefile و اسکریپت‌ها

از ریشهٔ پروژه (`make up`) یا داخل ماژول (`make -C laravel_deploy …` / `cd laravel_deploy && make …`).  
بدون Make: `./laravel_deploy/scripts/dev.sh …` و `./laravel_deploy/scripts/prod.sh …`.

| Make | اسکریپت | توضیح |
|---|---|---|
| `make env` | `./scripts/dev.sh env` | ساخت `laravel_deploy/.env` |
| `make up` | `./scripts/dev.sh up` | توسعه |
| `make up ENV=prod` | `./scripts/prod.sh up` | پروداکشن HTTP |
| `make up ENV=prod SSL=1` | `./scripts/prod.sh up --ssl` | پروداکشن + SSL |
| `make down` | `… down` | توقف و حذف کانتینرها |
| `make build` | `… build` | فقط بیلد |
| `make ps` | `… ps` | وضعیت |
| `make logs s=app` | `… logs app` | لاگ |
| `make ssl-logs` | `./scripts/prod.sh ssl-logs` | لاگ certbot |
| `make shell` | `… shell` | شل داخل `app` |
| `make artisan cmd="…"` | `… artisan …` | Artisan |
| `make composer cmd="…"` | `… composer …` | Composer |
| `make migrate` / `seed` | `… migrate` / `seed` | دیتابیس |
| `make optimize` | `… optimize` | کش لاراول |
| `make db-backup` | `… db-backup` | بکاپ MySQL |
| `make db-restore file=--latest` | `… db-restore --latest` | بازگردانی |
| `make vite` | `./scripts/dev.sh vite` | Vite با پروفایل frontend |

پارامترهای Make: `ENV=dev|prod` ، `SSL=0|1` ، `s=` ، `cmd=` ، `file=` ، `FORCE=1`

---

## 10. Backup و Restore دیتابیس

اسکریپت‌ها مستقل از نام پروژه هستند؛ فقط به سرویس Compose به نام `db` و `laravel_deploy/.env` وابسته‌اند.  
phpMyAdmin لازم نیست. برای `root`، پسورد از `MYSQL_ROOT_PASSWORD` **داخل** کانتینر خوانده می‌شود.

```bash
# بکاپ → laravel_deploy/backups/db/<database>_YYYYMMDD_HHMMSS.sql.gz
make db-backup

# آخرین بکاپ
make db-restore file=--latest

# فایل مشخص
make db-restore file=laravel_deploy/backups/db/waawshop_20260326_120000.sql.gz

# بدون تأیید تعاملی
FORCE=1 make db-restore file=--latest
```

مستقیم:

```bash
./laravel_deploy/scripts/backup-db.sh
./laravel_deploy/scripts/restore-db.sh --latest
RETENTION_DAYS=14 ./laravel_deploy/scripts/backup-db.sh
```

---

## 11. معماری Image (Dockerfile)

Multi-stage:

| Stage | نقش |
|---|---|
| `vendor` | ساخت `.env` با `APP_KEY` + `composer install --no-dev` + dump-autoload (با cache) |
| `frontend` | `npm ci` + `npm run build` و حذف `public/hot` (با cache) |
| `php_base` | اکستنشن‌ها + کاربر `app` |
| `production` | کد + assets + opcache prod + entrypoint |
| `nginx_production` | Nginx + همان `public/` image پروداکشن (شامل `/build`) |
| `development` | پایه PHP + Composer؛ سورس از bind-mount |

کاربر: `app` (UID/GID از build args).  
FPM master به‌صورت root می‌ماند؛ workerها با `app` اجرا می‌شوند.  
Horizon/Scheduler با `user: APP_UID:APP_GID` اجرا می‌شوند.

Context بیلد همیشه **ریشهٔ پروژه** است (`..` نسبت به `laravel_deploy/`).  
فایل ignore مؤثر: `laravel_deploy/Dockerfile.dockerignore`.

---

## 12. امنیت

اعمال‌شده در production:

- جداسازی شبکه `frontend` / `backend`
- Redis با `requirepass` اجباری
- `security_opt: no-new-privileges:true`
- `cap_drop: ALL` روی nginx، db، redis، horizon، scheduler
- Redis با `read_only: true` + `tmpfs`
- هدرهای امنیتی Nginx (`nosniff`, `SAMEORIGIN`, `Referrer-Policy`, …)
- مسدود کردن اجرای اسکریپت زیر `/storage`
- FPM بدون `pm.status_path`؛ `security.limit_extensions = .php`
- `expose_php = Off`؛ خطاها نمایش داده نمی‌شوند
- پورت MySQL/Redis در prod روی host publish **نمی‌شوند**

توصیه‌های عملیاتی:

- رمزهای نمونهٔ `.env.example` را در production نگه ندارید
- در صورت امکان `HTTP_BIND=127.0.0.1` + TLS (داخلی یا proxy)
- imageها را دوره‌ای به‌روز کنید
- به `laravel_deploy/.env` و volume بکاپ‌ها دسترسی محدود بدهید

---

## 13. استفاده در پروژهٔ Laravel دیگر

1. کل پوشهٔ `laravel_deploy/` را کپی کنید (و در صورت تمایل `Makefile` ریشه که به آن delegate می‌کند).
2. `cp laravel_deploy/.env.example laravel_deploy/.env` و مقادیر را عوض کنید (`COMPOSE_PROJECT_NAME`، رمزها).
3. در `.env` لاراول:
   ```env
   DB_CONNECTION=mysql
   DB_HOST=db
   DB_PORT=3306
   DB_DATABASE=...
   DB_USERNAME=...
   DB_PASSWORD=...
   REDIS_HOST=redis
   REDIS_PASSWORD=...
   QUEUE_CONNECTION=redis
   ```
4. اگر frontend متفاوت است، stage `frontend` باید `public/build/manifest.json` بسازد؛ خروجی Vite پیش‌فرض همین مسیر است.
5. اگر پکیج private Composer دارید، در بیلد `COMPOSER_AUTH` / SSH لازم است.

---

## 14. عیب‌یابی

### کانتینر بالا نمی‌آید

```bash
make ENV=prod ps
make ENV=prod logs s=app
make ENV=prod logs s=db
```

- `REDIS_PASSWORD` خالی → compose پروداکشن خطا می‌دهد (عمدی است).
- `SSL=1` بدون `SSL_DOMAIN` / `SSL_EMAIL` → خطا.

### قطع شدن SSH هنگام `make up ENV=prod`

معمولاً OOM است: بیلد (npm + compile اکستنشن PHP) حافظه VPS را پر می‌کند و کرنل فرآیندها / نشست SSH را می‌کشد.

```bash
# 1) داخل tmux/screen اجرا کن تا قطع SSH بیلد را نکشد
tmux new -s deploy
cd ~/waawshop/laravel_deploy

# 2) در صورت نیاز swap بساز (مثال ۱GB)
fallocate -l 1G /swapfile && chmod 600 /swapfile
mkswap /swapfile && swapon /swapfile

# 3) روی VPS ضعیف‌تر:
#    PHP_EXT_JOBS=1 در laravel_deploy/.env

make up ENV=prod
```

بعد از یک‌بار بیلد موفق، برای فقط ری‌استارت بدون بیلد:

```bash
SKIP_BUILD=1 make up ENV=prod
```

### صفحه HTML بدون CSS/JS (ظاهر خام)

علت رایج در `make up ENV=prod`: مرورگر فایل‌های `/build/*.css` را نمی‌گیرد.

1. داخل image نباید `public/hot` باشد؛ در غیر این صورت `@vite` به `localhost:5173` اشاره می‌کند.
2. `URL_SCHEMA=https` همراه با باز کردن سایت روی `http://` باعث می‌شود لینک CSS روی پورت 443 برود.
3. Nginx باید `/build/` را به‌صورت فایل استاتیک بدهد؛ fallback به `index.php` به‌جای CSS صفحه HTML برمی‌گرداند.

روی سرور:

```bash
make ENV=prod logs s=nginx
# باید manifest و یک فایل CSS داخل imageی nginx باشد:
docker compose -f laravel_deploy/docker-compose.yml --env-file laravel_deploy/.env \
  exec nginx sh -c 'ls /var/www/public/build/manifest.json /var/www/public/build/assets | head'
```

بعد از اصلاح، image را دوباره بسازید: `make up ENV=prod`.

### خطای اتصال دیتابیس از لاراول

- `DB_HOST=db` باشد (نه `127.0.0.1`) وقتی داخل شبکه Docker هستید.
- کاربر/رمز با `laravel_deploy/.env` یکی باشد.
- صبر کنید تا healthcheckی `db` سبز شود.

### SSL صادر نمی‌شود

```bash
make ENV=prod SSL=1 ssl-logs
```

بررسی کنید:

1. DNS به IP درست اشاره می‌کند  
2. از بیرون به `http://DOMAIN/.well-known/acme-challenge/` می‌رسید  
3. فایروال 80/443 باز است  
4. با `SSL_STAGING=1` اول تست کنید  

بعد از صدور موفق، Nginx باید به HTTPS سوییچ کند (لاگ `[nginx-ssl] reloaded`).

### دسترسی به فایل‌ها در develop (Permission)

`APP_UID` / `APP_GID` را با کاربر host هم‌تراز کنید:

```bash
id -u   # مثلا 1000
id -g
```

### پاک‌سازی کامل (خطرناک — داده پاک می‌شود)

```bash
make ENV=prod down
docker volume ls | grep $(grep COMPOSE_PROJECT_NAME laravel_deploy/.env | cut -d= -f2)
# در صورت نیاز:
# docker compose -f laravel_deploy/docker-compose.yml --env-file laravel_deploy/.env down -v
```

---

## مرجع سریع دستورات Compose

```bash
# Develop
docker compose -f laravel_deploy/docker-compose.yml \
  -f laravel_deploy/docker-compose.dev.yml \
  --env-file laravel_deploy/.env up -d --build

# Production
docker compose -f laravel_deploy/docker-compose.yml \
  --env-file laravel_deploy/.env up -d --build

# Production + SSL
docker compose -f laravel_deploy/docker-compose.yml \
  -f laravel_deploy/docker-compose.ssl.yml \
  --env-file laravel_deploy/.env up -d --build
```
