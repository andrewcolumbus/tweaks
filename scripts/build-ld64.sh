#!/usr/bin/env bash
# Builds Apple's classic ld64 (plus cctools) from source into Theos.
#
# Why: Apple removed ld-classic in Xcode 27. The new linker emits armv7 binaries
# without classic lazy binding, and those crash on iOS 5 and 6.
# See https://theos.dev/docs/32-bit-deployment
#
# No sudo. Installs only to $THEOS/toolchain/macosx/iphone.
set -euo pipefail

THEOS="${THEOS:-$HOME/theos}"
PREFIX="${PREFIX:-$THEOS/toolchain/macosx/iphone}"
WORK="${WORK:-$(mktemp -d "${TMPDIR:-/tmp}/ld64-build.XXXXXX")}"
NCPU="$(sysctl -n hw.ncpu)"
export JOBS="${JOBS:-$(( NCPU > 4 ? NCPU - 4 : NCPU ))}"

LIBTAPI_REV=2a57054
CCTOOLS_REV=7c795a0

fetch() { # url dir rev
  [ -d "$2/.git" ] || git clone --quiet "$1" "$2"
  git -C "$2" checkout --quiet "$3"
}

command -v cmake >/dev/null || { echo "cmake is required: brew install cmake" >&2; exit 1; }
mkdir -p "$WORK" "$PREFIX"
echo "Building in $WORK with $JOBS jobs; installing to $PREFIX"

fetch https://github.com/tpoechtrager/apple-libtapi.git "$WORK/apple-libtapi" "$LIBTAPI_REV"
fetch https://github.com/tpoechtrager/cctools-port.git "$WORK/cctools-port" "$CCTOOLS_REV"

(cd "$WORK/apple-libtapi" && INSTALLPREFIX="$PREFIX" ./build.sh && ./install.sh)

cd "$WORK/cctools-port/cctools"
./configure --prefix="$PREFIX" --with-libtapi="$PREFIX" --target=armv7-apple-darwin11
make -j "$JOBS"
make install

"$PREFIX/bin/armv7-apple-darwin11-ld" -v
