<?php

/**
 * Build-time helper: copy Laravel .env.example to .env and write APP_KEY.
 * Runs in the Composer vendor stage so the production image carries the key.
 */

$example = '.env.example';
$target = '.env';

if (!is_file($example)) {
    fwrite(STDERR, "Missing {$example}; cannot bake APP_KEY into the image.\n");
    exit(1);
}

$env = str_replace("\r\n", "\n", (string) file_get_contents($example));

if (!preg_match('/^APP_KEY=base64:.+/m', $env)) {
    $key = 'base64:'.base64_encode(random_bytes(32));

    if (preg_match('/^APP_KEY=/m', $env)) {
        $env = preg_replace('/^APP_KEY=.*$/m', 'APP_KEY='.$key, $env, 1);
    } else {
        $env = rtrim($env)."\nAPP_KEY={$key}\n";
    }
}

if (file_put_contents($target, $env) === false) {
    fwrite(STDERR, "Failed to write {$target} with APP_KEY.\n");
    exit(1);
}

chmod($target, 0600);
