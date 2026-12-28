client_max_body_size 10M;

add_header X-Content-Type-Options "nosniff" always;
add_header X-Frame-Options "SAMEORIGIN" always;
add_header Referrer-Policy "strict-origin-when-cross-origin" always;
add_header Permissions-Policy "camera=(), microphone=(), geolocation=()" always;
add_header X-Request-ID $request_id always;

location ~ /\.(?!well-known).* {
    deny all;
}

location ~* ^/storage/.*\.(?:php|phtml|phar|cgi|pl)$ {
    deny all;
}

location ~ \.php$ {
    try_files $uri =404;
    fastcgi_split_path_info ^(.+\.php)(/.+)$;
    fastcgi_pass app:9000;
    fastcgi_index index.php;
    include fastcgi_params;
    fastcgi_param HTTP_X_FORWARDED_FOR $remote_addr;
    fastcgi_param HTTP_X_FORWARDED_PROTO $scheme;
    fastcgi_param SCRIPT_FILENAME $document_root$fastcgi_script_name;
    fastcgi_param PATH_INFO $fastcgi_path_info;
    fastcgi_param HTTP_X_REQUEST_ID $request_id;
    fastcgi_param HTTPS $fcgi_https if_not_empty;
    fastcgi_hide_header X-Powered-By;
    fastcgi_read_timeout 60s;
}

# Vite build output must be real files. Falling through to index.php returns HTML
# and browsers refuse to apply it as CSS/JS when nosniff is set.
location ^~ /build/ {
    try_files $uri =404;
    access_log off;
    expires 1y;
    add_header Cache-Control "public, immutable";
    add_header X-Content-Type-Options "nosniff" always;
    add_header X-Frame-Options "SAMEORIGIN" always;
    add_header Referrer-Policy "strict-origin-when-cross-origin" always;
}

location ^~ /storage {
    alias /var/www/storage/app/public;
    try_files $uri $uri/ =404;
    access_log off;
    expires 30d;
    add_header X-Content-Type-Options "nosniff" always;
    add_header X-Frame-Options "SAMEORIGIN" always;
}

location / {
    try_files $uri $uri/ /index.php?$query_string;
    gzip_static on;
}
