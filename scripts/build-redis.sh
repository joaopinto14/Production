#!/bin/sh
# Called only during the Laravel build. Alpine 3.25 packages Redis and
# igbinary release candidates. Keep the stable modules in the APK inventory.
set -eu
php="php$1"
export PHPRC="/etc/$php" PHP_INI_SCAN_DIR="/etc/$php/conf.d"
work="$(mktemp -d)"
cd "$work"
apk add --no-cache lz4-libs zstd-libs
apk add --no-cache --virtual .redis-build build-base autoconf "$php-dev" lz4-dev zstd-dev curl

build_module() {
    module="$1" version="$2" checksum="$3" order="$4"
    shift 4
    src="$module-$version"
    curl -fsSL --retry 3 "https://pecl.php.net/get/$src.tgz" -o "$src.tgz"
    echo "$checksum  $src.tgz" | sha256sum -c -
    tar xzf "$src.tgz"
    cd "$src"
    # PHP 8.5 removed the unused compatibility header.
    if [ "$module" = igbinary ]; then
        sed -i '/ext\/standard\/php_smart_string.h/d' src/php7/php_igbinary.h
    fi
    "phpize${php#php}"
    ./configure --with-php-config="/usr/bin/php-config${php#php}" "$@"
    make -j2
    # Redis discovers the serializers through their development headers.
    if [ "$module" != redis ]; then make install-headers; fi
    root="$work/$module-root"
    mkdir -p "$root/usr/lib/$php/modules" "$root/etc/$php/conf.d"
    strip --strip-unneeded "modules/$module.so"
    cp "modules/$module.so" "$root/usr/lib/$php/modules/"
    echo "extension=$module" > "$root/etc/$php/conf.d/${order}_$module.ini"
    cd "$work"
    apk mkpkg -F "$root" -I "name:$php-pecl-$module" -I "version:$version-r0" \
        -I "description:Stable PECL $module for $php" -I "url:https://pecl.php.net/package/$module" \
        -I "arch:$(apk --print-arch)" -I "depends:$php" -o "$module.apk"
}

build_module igbinary 3.2.16 8bf25d465abc7973d9e2c9a3039a5f8eea635b23bc1477017ff3999ff95836da 10 --enable-igbinary
build_module msgpack 3.0.2 ed1493e7148da6397c36c4f93df1c34073ff9ab43c9e156ccbdcb3d906d05d1e 10 --with-msgpack
build_module redis 6.4.0 d57629a0f312a0b5e6ff7c8b68c57774c743904682ee0e7ac13a2f050cd1a97a 20 \
    --enable-redis --enable-redis-igbinary --enable-redis-msgpack \
    --enable-redis-lzf --enable-redis-lz4 --with-liblz4 --enable-redis-zstd

# Only these locally built packages are unsigned. No remote repository is used.
apk add --no-network --repositories-file /dev/null --allow-untrusted ./igbinary.apk ./msgpack.apk ./redis.apk
apk del --no-network --repositories-file /dev/null .redis-build
rm -rf "/usr/include/$php/ext/igbinary" "/usr/include/$php/ext/msgpack"
"$php" --ri redis
cd /
rm -rf "$work"
