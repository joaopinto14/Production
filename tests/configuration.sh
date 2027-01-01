#!/bin/sh
set -eu

. ./tests/lib.sh

section "Runtime configuration matrix"

IMAGE="$(image_for generic 8.5)"
ensure_image "${IMAGE}"
CONTAINER="production-config-$$"
APP_DIR="$(mktemp -d)"
mkdir -p "${APP_DIR}/custom__UPLOAD_MAX_SIZE__"
chmod 0755 "${APP_DIR}" "${APP_DIR}/custom__UPLOAD_MAX_SIZE__"
cat > "${APP_DIR}/custom__UPLOAD_MAX_SIZE__/index.php" <<'EOF_PHP'
<?php
echo implode('|', [
    ini_get('memory_limit'),
    ini_get('upload_max_filesize'),
    ini_get('post_max_size'),
    ini_get('date.timezone'),
]);
EOF_PHP
chmod 0644 "${APP_DIR}/custom__UPLOAD_MAX_SIZE__/index.php"

cleanup() {
    remove_container "${CONTAINER}"
    rm -rf "${APP_DIR}"
}
trap cleanup EXIT INT TERM

log "Checking environment overrides"
docker run -d \
    --name "${CONTAINER}" \
    -e TIMEZONE=Europe/Lisbon \
    -e PHP_MEMORY_LIMIT=192M \
    -e UPLOAD_MAX_SIZE=2M \
    -e DOCUMENT_ROOT=/var/www/html/custom__UPLOAD_MAX_SIZE__ \
    -v "${APP_DIR}:/var/www/html:ro" \
    "${IMAGE}" >/dev/null
wait_healthy "${CONTAINER}"

assert_eq '192M|2M|2M|Europe/Lisbon' "$(http_body "${CONTAINER}" /)" "PHP runtime override contract"

php_runtime="$(docker exec "${CONTAINER}" cat /run/production/php/conf.d/99-production-runtime.ini)"
assert_contains "${php_runtime}" 'memory_limit = 192M' "generated memory_limit"
assert_contains "${php_runtime}" 'upload_max_filesize = 2M' "generated upload_max_filesize"
assert_contains "${php_runtime}" 'post_max_size = 2M' "generated post_max_size"
assert_contains "${php_runtime}" 'date.timezone = Europe/Lisbon' "generated timezone"

nginx_dump="$(docker exec "${CONTAINER}" nginx -T 2>&1)"
assert_contains "${nginx_dump}" 'root /var/www/html/custom__UPLOAD_MAX_SIZE__;' "custom document root"
assert_contains "${nginx_dump}" 'client_max_body_size 2M;' "Nginx upload limit"

remove_container "${CONTAINER}"

log "Rejecting invalid timezones"
TMP_LOG="$(mktemp)"
if docker run --rm -e TIMEZONE=Invalid/Timezone "${IMAGE}" php -v >"${TMP_LOG}" 2>&1; then
    rm -f "${TMP_LOG}"
    fail "Invalid timezone unexpectedly succeeded."
fi
assert_contains "$(cat "${TMP_LOG}")" 'Invalid timezone: Invalid/Timezone' "invalid timezone error"
rm -f "${TMP_LOG}"

log "Rejecting missing document roots for web runtime"
TMP_LOG="$(mktemp)"
if docker run --rm -e DOCUMENT_ROOT=/does/not/exist "${IMAGE}" >"${TMP_LOG}" 2>&1; then
    rm -f "${TMP_LOG}"
    fail "Missing DOCUMENT_ROOT unexpectedly succeeded."
fi
assert_contains "$(cat "${TMP_LOG}")" 'DOCUMENT_ROOT does not exist: /does/not/exist' "missing document root error"
rm -f "${TMP_LOG}"

log "Allowing CLI commands without a web document root"
docker run --rm -e DOCUMENT_ROOT=/does/not/exist "${IMAGE}" php -r 'echo "cli-ok";' | grep -qx 'cli-ok' || fail "CLI command incorrectly depends on DOCUMENT_ROOT."

log "Rejecting unsafe or malformed configuration before starting services"
check_invalid() {
    key="$1"
    value="$2"
    message="$3"
    output="$(docker run --rm -e "${key}=${value}" "${IMAGE}" 2>&1)" && fail "${key} unexpectedly accepted an invalid value"
    assert_contains "${output}" "${message}" "invalid ${key} error"
}
check_invalid PHP_MEMORY_LIMIT 1 'Invalid PHP_MEMORY_LIMIT'
for key in PHP_MEMORY_LIMIT UPLOAD_MAX_SIZE; do
    for value in 0 0M 0100M 010M 008M 9999999999999999999999999G; do
        check_invalid "${key}" "${value}" "Invalid ${key}"
    done
done
check_invalid PHP_MEMORY_LIMIT 128MB 'Invalid PHP_MEMORY_LIMIT'
check_invalid PHP_MEMORY_LIMIT '128M;display_errors=On' 'Invalid PHP_MEMORY_LIMIT'
check_invalid UPLOAD_MAX_SIZE -1 'Invalid UPLOAD_MAX_SIZE'
check_invalid UPLOAD_MAX_SIZE '8M; client_max_body_size 0;' 'Invalid UPLOAD_MAX_SIZE'
check_invalid PHP_MEMORY_LIMIT "$(printf '128M\ndisplay_errors=On')" 'line breaks'
check_invalid UPLOAD_MAX_SIZE "$(printf '8M\n8M')" 'line breaks'
check_invalid DOCUMENT_ROOT '/var/www/html;include /tmp/evil.conf;' 'Invalid DOCUMENT_ROOT'
check_invalid DOCUMENT_ROOT relative/path 'Invalid DOCUMENT_ROOT'
check_invalid TIMEZONE '../UTC' 'Invalid timezone'

log "Rejecting ineffective PHP upload directives before CLI execution"
for directive in upload_max_filesize post_max_size; do
    printf '%s = 1M\n' "${directive}" > "${APP_DIR}/override.ini"
    chmod 0644 "${APP_DIR}/override.ini"
    if output="$(docker run --rm --network none -e UPLOAD_MAX_SIZE=2M \
        -v "${APP_DIR}/override.ini:/run/production/php/conf.d/zz-override.ini:ro" \
        "${IMAGE}" php -v 2>&1)"; then
        fail "CLI accepted an ineffective ${directive}"
    fi
    assert_contains "${output}" "Invalid UPLOAD_MAX_SIZE: PHP could not apply ${directive}" "effective ${directive}"
done

log "Accepting decimal bytes and mixed-case units across PHP versions"
for version in ${PHP_VERSIONS:-8.3 8.4 8.5}; do
    version_image="$(image_for generic "${version}")"
    if output="$(docker run --rm --network none -e PHP_MEMORY_LIMIT=1 "${version_image}" php -v 2>&1)"; then
        fail "PHP ${version} CLI accepted an ineffective memory limit"
    fi
    assert_contains "${output}" 'Invalid PHP_MEMORY_LIMIT: PHP could not apply memory_limit' "effective CLI memory limit (${version})"
    docker run --rm --network none -e PHP_MEMORY_LIMIT=134217728 -e UPLOAD_MAX_SIZE=512k \
        "${version_image}" php -r '
        exit(ini_parse_quantity(ini_get("memory_limit")) === 134217728
            && ini_parse_quantity(ini_get("upload_max_filesize")) === 524288
            && ini_parse_quantity(ini_get("post_max_size")) === 524288 ? 0 : 1);'
done

log "Preserving unlimited PHP memory and case-insensitive size units"
docker run --rm -e PHP_MEMORY_LIMIT=-1 -e UPLOAD_MAX_SIZE=2m "${IMAGE}" php -r \
    'exit(ini_get("memory_limit") === "-1" && ini_get("upload_max_filesize") === "2m" ? 0 : 1);'

printf '%s\n' 'Runtime configuration tests passed.'
