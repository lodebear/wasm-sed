#!/usr/bin/env bash
# Build GNU sed as a WASI Preview 2 component for the Lodebear sandbox.
# See WASI-BUILD.md for the toolchain, the settings and the runtime contract.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
: "${WASI_SDK_PATH:?Set WASI_SDK_PATH to wasi-sdk 35}"
SYSROOT="${WASI_SYSROOT:-$ROOT/../wasi-libc/sysroot-wasip2}"
BUILD_DIR="${SED_BUILD_DIR:-$ROOT/build-wasip2}"
JOBS="${JOBS:-8}"
# The upstream release. "git describe" would count the port commits as well.
RELEASE=4.10
# libc functions that wasi/compat.c wraps at link time.
WRAP=(fchmod)

if [[ ! -d "$SYSROOT" ]]; then
  echo "Sysroot not found at $SYSROOT. Build lodebear/wasi-libc first." >&2
  exit 1
fi
mkdir -p "$BUILD_DIR/wasi"
BUILD_DIR="$(cd "$BUILD_DIR" && pwd)"

# Generate configure from the checkout and its pinned gnulib submodule.
cd "$ROOT"
if [[ ! -f configure ]]; then
  [[ -f gnulib/gnulib-tool ]] || git submodule update --init gnulib
  echo "$RELEASE" >.tarball-version
  ./bootstrap --no-git --gnulib-srcdir=gnulib --skip-po
fi

export CC="$WASI_SDK_PATH/bin/clang --target=wasm32-wasip2 --sysroot=$SYSROOT -ffile-prefix-map=$ROOT=/src/sed -ffile-prefix-map=$SYSROOT=/sysroot"
export AR="$WASI_SDK_PATH/bin/llvm-ar" RANLIB="$WASI_SDK_PATH/bin/llvm-ranlib"
export CFLAGS="${CFLAGS:--O2}"
export CPPFLAGS="${CPPFLAGS:-} -I$ROOT/wasi/include -D_WASI_EMULATED_SIGNAL -D_WASI_EMULATED_PROCESS_CLOCKS -D_WASI_EMULATED_GETPID -D_WASI_EMULATED_MMAN"
export LDFLAGS="${LDFLAGS:-} -L$BUILD_DIR/wasi ${WRAP[*]/#/-Wl,--wrap=}"
export LIBS="-lwasicompat -lwasi-emulated-signal -lwasi-emulated-process-clocks -lwasi-emulated-getpid -lwasi-emulated-mman"
export PKG_CONFIG_LIBDIR=/nonexistent PKG_CONFIG_PATH=
# Answers for the configure tests that a cross build cannot run.
export CONFIG_SITE="$ROOT/wasi/config.site"

# A configured directory keeps its compiler and sysroot. Do not mix two.
if [[ -f "$BUILD_DIR/Makefile" ]] && ! grep -Fqx "CC = $CC" "$BUILD_DIR/Makefile"; then
  echo "The compiler or the sysroot changed. Use a fresh SED_BUILD_DIR." >&2
  exit 1
fi

# Build the compat layer first: the configure link tests use it.
cd "$BUILD_DIR"
$CC $CFLAGS $CPPFLAGS -Wall -Wextra -c "$ROOT/wasi/compat.c" -o wasi/compat.o
rm -f wasi/libwasicompat.a
"$AR" rcs wasi/libwasicompat.a wasi/compat.o

if [[ ! -f Makefile ]]; then
  "$ROOT/configure" --host=wasm32-wasip2 --build="$("$ROOT/build-aux/config.guess")" \
    --disable-nls --disable-acl --without-selinux --disable-gcc-warnings
fi

# The Makefile does not know libwasicompat.a: always link again. Stay in the
# top directory and skip the manual, the translations and the gnulib tests.
rm -f sed/sed
make -j"$JOBS" SUBDIRS=. INFO_DEPS= MANS=
echo "Built $BUILD_DIR/sed/sed"
