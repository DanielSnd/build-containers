#!/usr/bin/env bash
# Adds what the sentry module (sentry-native + crashpad, built by SCons through CMake) needs
# on top of existing images, without rebuilding the toolchains.
#   linux:   libcurl in the x86_64 SDK buildroot sysroot (the sysroot already has zlib and the
#            SDK ships cmake). Built without TLS: it is only linked against, players' machines
#            use their own libcurl.so.4.
#   windows: cmake and uasm (MASM-compatible assembler for crashpad's .asm files under MinGW).
# The previous images stay tagged as <tag>-presentry for rollback.
# Usage: ./add_sentry_deps.sh [tag]   (default: 4.8-f43)
set -e

basedir=$(cd $(dirname "$0"); pwd)
source $basedir/setup.sh

tag=${1:-4.8-f43}

ctx=$(mktemp -d)
trap 'rmdir "$ctx"' EXIT

read -r -d '' linux_containerfile <<'EOF' || true
RUN export CURL_VERSION=8.5.0 && \
    export PATH=$GODOT_SDK_LINUX_X86_64/bin:$PATH && \
    cd /tmp && \
    curl -LO https://curl.se/download/curl-${CURL_VERSION}.tar.xz && \
    tar xf curl-${CURL_VERSION}.tar.xz && \
    cd curl-${CURL_VERSION} && \
    ./configure --host=x86_64-godot-linux-gnu --prefix=/usr --enable-shared --disable-static \
      --without-ssl --without-libpsl --without-zlib --without-brotli --without-zstd \
      --without-nghttp2 --without-libidn2 --disable-ldap --disable-manual --disable-docs && \
    make -j$(nproc) && \
    make install DESTDIR=$GODOT_SDK_LINUX_X86_64/x86_64-godot-linux-gnu/sysroot && \
    cd /tmp && rm -rf curl-${CURL_VERSION} curl-${CURL_VERSION}.tar.xz
EOF

read -r -d '' windows_containerfile <<'EOF' || true
RUN dnf -y install --setopt=install_weak_deps=False cmake gcc && \
    cd /tmp && \
    curl -L https://github.com/Terraspace/UASM/archive/refs/heads/v2.57.tar.gz | tar xz && \
    cd UASM-2.57 && \
    make -f Makefile-Linux-GCC-64.mak CC="gcc -std=gnu17 -fcommon -Wno-error=incompatible-pointer-types -Wno-error=int-conversion -Wno-error=implicit-function-declaration" && \
    install -m 755 GccUnixR/uasm /usr/local/bin/uasm && \
    cd /tmp && rm -rf UASM-2.57
EOF

for p in linux windows; do
  if ! "$podman" image exists "godot-$p:${tag}"; then
    echo "Skipping $p: godot-$p:${tag} not found."
    continue
  fi
  if ! "$podman" image exists "godot-$p:${tag}-presentry"; then
    "$podman" tag "godot-$p:${tag}" "godot-$p:${tag}-presentry"
  fi
  echo "Building godot-$p:${tag} from godot-$p:${tag}-presentry..."
  if [ "$p" == "linux" ]; then body="$linux_containerfile"; else body="$windows_containerfile"; fi
  printf 'FROM localhost/godot-%s:%s-presentry\n%s\n' "$p" "$tag" "$body" \
    | "$podman" build -t "godot-$p:${tag}" -f - "$ctx"
done

if "$podman" image exists "godot-linux:${tag}"; then
  "$podman" run --rm "godot-linux:${tag}" bash -c 'ls $GODOT_SDK_LINUX_X86_64/x86_64-godot-linux-gnu/sysroot/usr/lib/libcurl.so.4 && $GODOT_SDK_LINUX_X86_64/bin/cmake --version | head -1'
fi
if "$podman" image exists "godot-windows:${tag}"; then
  "$podman" run --rm "godot-windows:${tag}" bash -c 'cmake --version | head -1 && command -v uasm'
fi
