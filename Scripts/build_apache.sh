#!/bin/bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
OUT_BIN="${1:-$PROJECT_DIR/build/bin/airamp-httpd}"
WORK_DIR="${AIRAMP_APACHE_WORK_DIR:-/tmp/airamp-apache-build}"
PREFIX="$WORK_DIR/stage"
DEPS="$WORK_DIR/deps"
NCPU="$(sysctl -n hw.ncpu)"

if [ -z "${SDKROOT:-}" ] && [ -d "/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk" ]; then
    export SDKROOT="/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk"
fi

HTTPD_VER="2.4.72"
APR_VER="1.7.6"
APR_UTIL_VER="1.6.6"
PCRE2_VER="10.50"
OPENSSL_VER="3.5.10"

mkdir -p "$WORK_DIR/src" "$DEPS" "$PREFIX" "$(dirname "$OUT_BIN")"
cd "$WORK_DIR/src"

download() {
    local url="$1"
    local file="$2"
    if [ ! -f "$file" ]; then
        echo "==> Downloading $file..."
        curl -fsSL "$url" -o "$file"
    fi
}

download "https://downloads.apache.org/httpd/httpd-$HTTPD_VER.tar.gz" "httpd-$HTTPD_VER.tar.gz"
download "https://downloads.apache.org/apr/apr-$APR_VER.tar.gz" "apr-$APR_VER.tar.gz"
download "https://downloads.apache.org/apr/apr-util-$APR_UTIL_VER.tar.gz" "apr-util-$APR_UTIL_VER.tar.gz"
download "https://github.com/PCRE2Project/pcre2/releases/download/pcre2-$PCRE2_VER/pcre2-$PCRE2_VER.tar.gz" "pcre2-$PCRE2_VER.tar.gz"
download "https://github.com/openssl/openssl/releases/download/openssl-$OPENSSL_VER/openssl-$OPENSSL_VER.tar.gz" "openssl-$OPENSSL_VER.tar.gz"

export CFLAGS="-O2 -isysroot $SDKROOT -mmacosx-version-min=15.0"
export LDFLAGS="-isysroot $SDKROOT -mmacosx-version-min=15.0"

# 1. Static PCRE2
if [ ! -f "$DEPS/lib/libpcre2-8.a" ]; then
    echo "==> Building static PCRE2 $PCRE2_VER..."
    rm -rf "pcre2-$PCRE2_VER"
    tar -xzf "pcre2-$PCRE2_VER.tar.gz"
    (cd "pcre2-$PCRE2_VER" && \
        ./configure --prefix="$DEPS" --disable-shared --enable-static --disable-pcre2grep-libz --disable-pcre2grep-libbz2 >/dev/null && \
        make -j"$NCPU" >/dev/null && \
        make install >/dev/null)
fi

# 2. Static OpenSSL 3.5 LTS
if [ ! -f "$DEPS/lib/libssl.a" ]; then
    echo "==> Building static OpenSSL $OPENSSL_VER..."
    rm -rf "openssl-$OPENSSL_VER"
    tar -xzf "openssl-$OPENSSL_VER.tar.gz"
    (cd "openssl-$OPENSSL_VER" && \
        ./Configure darwin64-$(uname -m)-cc no-shared no-tests no-docs --prefix="$DEPS" --libdir=lib >/dev/null && \
        make -j"$NCPU" build_libs >/dev/null && \
        make install_dev >/dev/null)
fi

# 3. Static APR 1.7
if [ ! -f "$DEPS/lib/libapr-1.a" ]; then
    echo "==> Building static APR $APR_VER..."
    rm -rf "apr-$APR_VER"
    tar -xzf "apr-$APR_VER.tar.gz"
    (cd "apr-$APR_VER" && \
        ./configure --prefix="$DEPS" --disable-shared --enable-static >/dev/null && \
        make -j"$NCPU" >/dev/null && \
        make install >/dev/null)
fi

# 4. Static APR-Util 1.6
if [ ! -f "$DEPS/lib/libaprutil-1.a" ]; then
    echo "==> Building static APR-Util $APR_UTIL_VER..."
    rm -rf "apr-util-$APR_UTIL_VER"
    tar -xzf "apr-util-$APR_UTIL_VER.tar.gz"
    (cd "apr-util-$APR_UTIL_VER" && \
        ./configure --prefix="$DEPS" --with-apr="$DEPS" --with-expat="$SDKROOT/usr" --disable-shared --enable-static >/dev/null && \
        make -j"$NCPU" >/dev/null && \
        make install >/dev/null)
fi

# 5. Static Apache HTTP Server 2.4 linked purely against static APR, APR-Util, PCRE2, OpenSSL
echo "==> Building self-contained Apache httpd $HTTPD_VER..."
rm -rf "httpd-$HTTPD_VER"
tar -xzf "httpd-$HTTPD_VER.tar.gz"

(cd "httpd-$HTTPD_VER" && \
    PKG_CONFIG_PATH="$DEPS/lib/pkgconfig" \
    ./configure \
        --prefix="$PREFIX" \
        --with-apr="$DEPS" \
        --with-apr-util="$DEPS" \
        --with-expat="$SDKROOT/usr" \
        --with-z="$SDKROOT/usr" \
        --with-pcre="$DEPS/bin/pcre2-config" \
        --with-ssl="$DEPS" \
        --with-mpm=event \
        --enable-so \
        --enable-mods-shared="" \
        --enable-static-support \
        --enable-mods-static="unixd authn_core authn_file authz_core authz_host authz_user auth_basic access_compat log_config env headers setenvif mime autoindex dir alias rewrite proxy proxy_fcgi proxy_http ssl socache_shmcb slotmem_shm deflate expires filter negotiation" \
        --disable-proxy-hcheck --disable-watchdog \
        --disable-lua --disable-http2 --disable-brotli --disable-md >/dev/null && \
    make -j"$NCPU" >/dev/null)

if [ -f "httpd-$HTTPD_VER/.libs/httpd" ]; then
    cp "httpd-$HTTPD_VER/.libs/httpd" "$OUT_BIN"
else
    cp "httpd-$HTTPD_VER/httpd" "$OUT_BIN"
fi
chmod +x "$OUT_BIN"
strip -x "$OUT_BIN" || true

# Verify self-contained binary (only Apple /usr/lib dependencies)
echo "==> Built: $OUT_BIN"
ls -lh "$OUT_BIN"
otool -L "$OUT_BIN"
"$OUT_BIN" -V | head -n 5
"$OUT_BIN" -l
