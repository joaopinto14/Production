#!/bin/sh
set -eu

. ./tests/lib.sh

section "Docker stdout/stderr logging contract"

IMAGE="$(image_for generic 8.5)"
ensure_image "${IMAGE}"
CONTAINER="production-logging-$$"
APP_DIR="$(mktemp -d)"
chmod 0755 "${APP_DIR}"
cat > "${APP_DIR}/index.php" <<'EOF_PHP'
<?php echo 'logging-ok';
EOF_PHP
cat > "${APP_DIR}/error.php" <<'EOF_PHP'
<?php error_log('production-log-probe'); echo 'error-log-ok';
EOF_PHP
chmod 0644 "${APP_DIR}/index.php" "${APP_DIR}/error.php"

cleanup() {
    remove_container "${CONTAINER}"
    rm -rf "${APP_DIR}"
}
trap cleanup EXIT INT TERM

docker run -d --name "${CONTAINER}" -v "${APP_DIR}:/var/www/html:ro" "${IMAGE}" >/dev/null
wait_healthy "${CONTAINER}"
assert_eq 'error-log-ok' "$(http_body "${CONTAINER}" /error.php)" "logging probe response"
docker exec "${CONTAINER}" wget -q -O /dev/null --header 'Referer: https://example.invalid/ref-marker' \
    'http://127.0.0.1:8080/original-path?key=query-marker'
sleep 1

logs="$(docker logs "${CONTAINER}" 2>&1)"
assert_contains "${logs}" 'production-log-probe' "PHP application log must reach Docker logs"
assert_contains "${logs}" '"request":"GET /error.php HTTP/1.1"' "Nginx access log must reach Docker logs"

access="$(printf '%s' "${logs}" | grep '"request":"GET /original-path')"
assert_contains "${access}" 'GET /original-path HTTP/1.1' "original path without query"
assert_not_contains "${access}" 'query-marker' "query leaked to access log"
assert_not_contains "${access}" 'ref-marker' "referer leaked to access log"

json_line="$(printf '%s\n' "${logs}" | grep '"request":"GET /error.php HTTP/1.1"' | tail -n 1)"
[ -n "${json_line}" ] || fail "Could not find JSON access log line."
printf '%s' "${json_line}" | docker run --rm -i "${IMAGE}" php -r '
    $line = stream_get_contents(STDIN);
    $decoded = json_decode($line, true);
    if (!is_array($decoded) || ($decoded["status"] ?? null) !== 200) {
        fwrite(STDERR, "Invalid JSON access log: $line\n");
        exit(1);
    }
' || fail "Nginx access log is not valid JSON."

log "Checking Laravel web logs after dropping from root to www"
remove_container "${CONTAINER}"
IMAGE="$(image_for laravel 8.5)"
ensure_image "${IMAGE}"
mkdir -m 0755 "${APP_DIR}/public"
cp "${APP_DIR}/error.php" "${APP_DIR}/public/index.php"
docker run -d --name "${CONTAINER}" --network none --user 0:0 \
    -v "${APP_DIR}:/var/www/html:ro" "${IMAGE}" >/dev/null
wait_healthy "${CONTAINER}"
assert_eq 'error-log-ok' "$(http_body "${CONTAINER}" /)" "Laravel logging probe response"
sleep 1
logs="$(docker logs "${CONTAINER}" 2>&1)"
assert_contains "${logs}" 'Runtime user: 10001:10001' "web privilege drop"
assert_contains "${logs}" 'production-log-probe' "FPM stderr after privilege drop"
assert_contains "${logs}" '"request":"GET / HTTP/1.1"' "Nginx stdout after privilege drop"

printf '%s\n' 'Logging contract tests passed.'
