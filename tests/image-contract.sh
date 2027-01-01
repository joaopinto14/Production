#!/bin/sh
set -eu

. ./tests/lib.sh

section "Image contract validation"

PHP_VERSIONS="${PHP_VERSIONS:-8.3 8.4 8.5}"
VARIANTS="${VARIANTS:-generic laravel}"

for variant in ${VARIANTS}; do
    for php_version in ${PHP_VERSIONS}; do
        image="$(image_for "${variant}" "${php_version}")"
        ensure_image "${image}"
        log "Checking ${image}"

        assert_eq "www" "$(docker image inspect "${image}" --format '{{.Config.User}}')" "runtime user"
        assert_eq "${TEST_VERSION}" "$(docker image inspect "${image}" --format '{{index .Config.Labels "org.opencontainers.image.version"}}')" "OCI version"
        assert_eq "${php_version}" "$(docker image inspect "${image}" --format '{{index .Config.Labels "io.joaopinto.production.php-version"}}')" "PHP label"
        assert_eq "${variant}" "$(docker image inspect "${image}" --format '{{index .Config.Labels "io.joaopinto.production.variant"}}')" "variant label"
        assert_eq "10001" "$(docker image inspect "${image}" --format '{{index .Config.Labels "io.joaopinto.production.runtime-uid"}}')" "runtime UID label"
        assert_eq "10001" "$(docker image inspect "${image}" --format '{{index .Config.Labels "io.joaopinto.production.runtime-gid"}}')" "runtime GID label"
        assert_eq "8080" "$(docker image inspect "${image}" --format '{{index .Config.Labels "io.joaopinto.production.runtime-port"}}')" "runtime port label"

        entrypoint="$(docker image inspect "${image}" --format '{{json .Config.Entrypoint}}')"
        command="$(docker image inspect "${image}" --format '{{json .Config.Cmd}}')"
        ports="$(docker image inspect "${image}" --format '{{json .Config.ExposedPorts}}')"
        health="$(docker image inspect "${image}" --format '{{json .Config.Healthcheck.Test}}')"
        envs="$(docker image inspect "${image}" --format '{{range .Config.Env}}{{println .}}{{end}}')"

        assert_eq '["/usr/local/bin/production"]' "${entrypoint}" "init/entrypoint contract"
        assert_eq '["/usr/local/bin/production-runtime"]' "${command}" "command contract"
        assert_contains "${ports}" '8080/tcp' "exposed port contract"
        assert_contains "${health}" '/usr/local/bin/production-healthcheck' "healthcheck contract"
        assert_contains "${envs}" 'TIMEZONE=UTC' "timezone default"
        assert_contains "${envs}" 'PHP_MEMORY_LIMIT=128M' "memory default"
        assert_contains "${envs}" 'UPLOAD_MAX_SIZE=8M' "upload default"

        actual_php="$(docker run --rm "${image}" php -r 'echo PHP_MAJOR_VERSION, ".", PHP_MINOR_VERSION;')"
        assert_eq "${php_version}" "${actual_php}" "PHP runtime version"

        runtime_uid="$(docker run --rm --entrypoint /usr/bin/id "${image}" -u)"
        runtime_gid="$(docker run --rm --entrypoint /usr/bin/id "${image}" -g)"
        assert_eq "10001" "${runtime_uid}" "stable runtime UID"
        assert_eq "10001" "${runtime_gid}" "stable runtime GID"
        assert_ne "0" "${runtime_uid}" "image must not run as root"

        slot="$(printf '%s' "${php_version}" | tr -d '.')"
        docker run --rm --entrypoint /bin/sh "${image}" -c "
            set -eu
            [ \"\$(readlink /usr/local/bin/php)\" = \"/usr/bin/php${slot}\" ]
            [ \"\$(readlink /usr/local/sbin/php-fpm)\" = \"/usr/sbin/php-fpm${slot}\" ]
            [ \"\$(readlink /etc/php-active)\" = \"/etc/php${slot}\" ]
            ! command -v supervisord >/dev/null 2>&1
            ! command -v python3 >/dev/null 2>&1
            ! apk info -e supervisor >/dev/null 2>&1
            test -x /usr/local/bin/production-runtime
            test -x /usr/local/bin/production
            test -x /usr/local/bin/production-healthcheck
            test -x /sbin/tini
        "

        if [ "${variant}" = "generic" ]; then
            docker run --rm "${image}" php -r '
                $required = ["ctype","curl","fileinfo","mbstring","openssl","PDO","Phar","session","tokenizer","xml","Zend OPcache"];
                $forbidden = ["bcmath","dom","intl","pcntl","pdo_mysql","pdo_pgsql","pdo_sqlite","redis","igbinary","msgpack","zip"];
                foreach ($required as $ext) { if (!extension_loaded($ext)) { fwrite(STDERR, "Missing extension: $ext\n"); exit(1); } }
                foreach ($forbidden as $ext) { if (extension_loaded($ext)) { fwrite(STDERR, "Unexpected generic extension: $ext\n"); exit(1); } }
            '
        else
            docker run --rm "${image}" php -r '
                $required = [
                    "ctype","curl","dom","fileinfo","filter","hash","mbstring","openssl","pcre","PDO","Phar","session","tokenizer","xml","Zend OPcache",
                    "bcmath","intl","pcntl","pdo_mysql","pdo_pgsql","pdo_sqlite","redis","zip"
                ];
                foreach ($required as $ext) { if (!extension_loaded($ext)) { fwrite(STDERR, "Missing Laravel extension: $ext\n"); exit(1); } }
                foreach (["redis"=>"6.4.0", "igbinary"=>"3.2.16", "msgpack"=>"3.0.2"] as $ext => $version) {
                    if (phpversion($ext) !== $version) throw new Exception("Unexpected $ext version");
                }
                $redis = new Redis();
                $value = ["id" => 123, "data" => str_repeat("test", 512)];
                foreach ([Redis::SERIALIZER_IGBINARY, Redis::SERIALIZER_MSGPACK] as $serializer) {
                    if (!$redis->setOption(Redis::OPT_SERIALIZER, $serializer)) throw new Exception("Serializer unavailable");
                    foreach ([Redis::COMPRESSION_LZF, Redis::COMPRESSION_LZ4, Redis::COMPRESSION_ZSTD] as $compression) {
                        if (!$redis->setOption(Redis::OPT_COMPRESSION, $compression)
                            || $redis->_unpack($redis->_pack($value)) !== $value) {
                            throw new Exception("Redis round trip failed for $serializer / $compression");
                        }
                    }
                }
            '
        fi

        log "Checking offline identity and package failures"
        docker run --rm --network none --user 0:0 "${image}" sh -ec '
            test "$(id -u):$(id -g)" = 10001:10001
            test "$(cat /proc/1/comm)" = tini
            test "$1" = "literal * argument"
        ' sh 'literal * argument'
        if output="$(docker run --rm --network none -e EXTRA_PACKAGES=curl "${image}" echo unexpected 2>&1)"; then
            fail "Unprivileged installation succeeded"
        fi
        assert_contains "${output}" 'EXTRA_PACKAGES requires' "non-root refusal"
        if output="$(docker run --rm --network none --user 0:0 -e EXTRA_PACKAGES=production-nonexistent-package "${image}" echo unexpected 2>&1)"; then
            fail "Startup continued after failed APK installation"
        fi
        assert_contains "${output}" 'production-nonexistent-package' "real APK failure"
        assert_not_contains "${output}" 'unexpected' "application ran after APK failure"

        log "Reading and executing a Phar archive (${variant}/${php_version})"
        docker run --rm -i "${image}" php < tests/phar.php \
            || fail "Phar archive contract failed (${variant}/${php_version})."
    done
done

printf '%s\n' 'Image contract validation passed.'
