#!/bin/sh
set -eu

umask 027

TIMEZONE="${TIMEZONE:-UTC}"
PRODUCTION_VARIANT="${PRODUCTION_VARIANT:-generic}"
PHP_MEMORY_LIMIT="${PHP_MEMORY_LIMIT:-128M}"
UPLOAD_MAX_SIZE="${UPLOAD_MAX_SIZE:-8M}"

case "${PRODUCTION_VARIANT}" in
    generic)
        DEFAULT_DOCUMENT_ROOT="/var/www/html"
        NGINX_TEMPLATE="/etc/nginx/default.conf.template"
        ;;
    laravel)
        DEFAULT_DOCUMENT_ROOT="/var/www/html/public"
        NGINX_TEMPLATE="/etc/nginx/laravel.conf.template"
        ;;
    *)
        printf '[Production] ERROR: Unsupported variant: %s\n' "${PRODUCTION_VARIANT}" >&2
        exit 1
        ;;
esac

DOCUMENT_ROOT="${DOCUMENT_ROOT:-${DEFAULT_DOCUMENT_ROOT}}"
NGINX_CONF="/run/production/nginx/http.d/default.conf"
PHP_RUNTIME_CONF="/run/production/php/conf.d/99-production-runtime.ini"

log() {
    printf '[Production] %s\n' "$*"
}

fail() {
    printf '[Production] ERROR: %s\n' "$*" >&2
    exit 1
}

escape_sed() {
    printf '%s' "$1" | sed 's/[&|\\]/\\&/g'
}

validate_configuration() {
    # Values become INI/Nginx directives. Accept only their documented syntax.
    printf '%s\n' "${PHP_MEMORY_LIMIT}" | LC_ALL=C grep -Eq '^(-1|[1-9][0-9]*[kKmMgG]?)$' \
        || fail "Invalid PHP_MEMORY_LIMIT: expected positive decimal bytes, K/M/G, or -1"
    printf '%s\n' "${UPLOAD_MAX_SIZE}" | LC_ALL=C grep -Eq '^[1-9][0-9]*[kKmMgG]?$' \
        || fail "Invalid UPLOAD_MAX_SIZE: expected positive decimal bytes or K/M/G"
    case "${PHP_MEMORY_LIMIT}${UPLOAD_MAX_SIZE}${TIMEZONE}${DOCUMENT_ROOT}" in
        *"$(printf '\r')"*|*'
'*) fail "Configuration values must not contain line breaks" ;;
    esac
    case "${TIMEZONE}" in
        ''|/*|*..*|*[!a-zA-Z0-9_+/-]*) fail "Invalid timezone: ${TIMEZONE}" ;;
    esac
    # DOCUMENT_ROOT is only used by Nginx in web mode; preserve CLI behavior.
    case "${1:-}" in
        /usr/local/bin/production-runtime|production-runtime)
            case "${DOCUMENT_ROOT}" in
                /*) ;;
                *) fail "Invalid DOCUMENT_ROOT: expected an absolute path" ;;
            esac
            case "${DOCUMENT_ROOT}" in
                *[!a-zA-Z0-9_./-]*) fail "Invalid DOCUMENT_ROOT: use letters, digits, /, ., _, or -" ;;
            esac
            ;;
    esac
}

prepare_runtime() {
    mkdir -p \
        /run/production/nginx/http.d \
        /run/production/nginx/client_body \
        /run/production/nginx/proxy \
        /run/production/nginx/fastcgi \
        /run/production/nginx/uwsgi \
        /run/production/nginx/scgi \
        /run/production/php/conf.d
}

configure_timezone() {
    [ -f "/usr/share/zoneinfo/${TIMEZONE}" ] || fail "Invalid timezone: ${TIMEZONE}"
    export TZ="${TIMEZONE}"
}

configure_php() {
    cat > "${PHP_RUNTIME_CONF}" <<EOF_PHP
memory_limit = ${PHP_MEMORY_LIMIT}
upload_max_filesize = ${UPLOAD_MAX_SIZE}
post_max_size = ${UPLOAD_MAX_SIZE}
date.timezone = ${TIMEZONE}
EOF_PHP
    # PHP can warn and silently retain its previous limit. Check before exec.
    php -r '
        set_error_handler(static function ($severity, $message) {
            throw new RuntimeException($message);
        });
        foreach ([
            "memory_limit" => ["PHP_MEMORY_LIMIT", $argv[1]],
            "upload_max_filesize" => ["UPLOAD_MAX_SIZE", $argv[2]],
            "post_max_size" => ["UPLOAD_MAX_SIZE", $argv[2]],
        ] as $directive => [$variable, $requested]) {
            try {
                $expected = ini_parse_quantity($requested);
                $actual = ini_parse_quantity(ini_get($directive));
                if ($expected === $actual && ($expected > 0 || $requested === "-1")) {
                    continue;
                }
            } catch (Throwable $error) {
                // Overflow and other parser warnings invalidate the setting.
            }
            fwrite(STDERR, "[Production] ERROR: Invalid $variable: PHP could not apply $directive\n");
            exit(1);
        }
    ' -- "${PHP_MEMORY_LIMIT}" "${UPLOAD_MAX_SIZE}" || fail "PHP runtime configuration check failed"
}

configure_nginx() {
    [ -f "${NGINX_TEMPLATE}" ] || fail "Nginx template not found: ${NGINX_TEMPLATE}"
    [ -d "${DOCUMENT_ROOT}" ] || fail "DOCUMENT_ROOT does not exist: ${DOCUMENT_ROOT}"

    document_root_escaped="$(escape_sed "${DOCUMENT_ROOT}")"
    upload_max_size_escaped="$(escape_sed "${UPLOAD_MAX_SIZE}")"

    sed \
        -e "s|__UPLOAD_MAX_SIZE__|${upload_max_size_escaped}|g" \
        -e "s|__DOCUMENT_ROOT__|${document_root_escaped}|g" \
        "${NGINX_TEMPLATE}" > "${NGINX_CONF}"
}

case "${1:-}" in
    scheduler|queue|artisan)
        shortcut="$1"
        shift
        [ "${PRODUCTION_VARIANT}" = laravel ] || fail "${shortcut} requires the Laravel image."
        [ -f artisan ] || fail "Artisan not found in $(pwd). Mount the Laravel application and set working_dir."
        case "${shortcut}" in
            scheduler) set -- php artisan schedule:work "$@" ;;
            queue) set -- php artisan queue:work "$@" ;;
            artisan) set -- php artisan "$@" ;;
        esac
        ;;
esac

validate_configuration "${1:-}"
prepare_runtime
configure_timezone
configure_php

case "${1:-}" in
    /usr/local/bin/production-runtime|production-runtime)
        configure_nginx
        log "Version ${PRODUCTION_VERSION:-unknown}"
        log "Variant ${PRODUCTION_VARIANT}"
        log "PHP $(php -r 'echo PHP_VERSION;')"
        log "Runtime user: $(id -u):$(id -g)"
        log "Document root: ${DOCUMENT_ROOT}"
        log "Listening on: 8080"
        printf '%s\n' web > /run/production/mode
        ;;
    *)
        printf '%s\n' cli > /run/production/mode
        ;;
esac

printf '%s\n' "$$" > /run/production/command.pid
exec "$@"
