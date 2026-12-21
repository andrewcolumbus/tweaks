#!/usr/bin/env bash
# Downloads mbedTLS, which gives 6Scale modern TLS. iOS 6's own TLS is too old to rely on.
set -euo pipefail
VERSION=3.6.8
SHA256=bc54b818e87f49c0b3281dd85d24adaede0e63b4e822e3fbd49c005a38b9595b
cd "$(dirname "$0")/vendor"

[ ! -e mbedtls/library/ssl_tls.c ] || { echo "Already here: vendor/mbedtls"; exit 0; }
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
curl -fsSL -o "$tmp/m.tar.bz2" "https://github.com/Mbed-TLS/mbedtls/releases/download/mbedtls-$VERSION/mbedtls-$VERSION.tar.bz2"
echo "$SHA256  $tmp/m.tar.bz2" | shasum -a 256 -c - >/dev/null || { echo "Checksum mismatch" >&2; exit 1; }
tar -xjf "$tmp/m.tar.bz2" -C "$tmp"
mkdir -p mbedtls
cp -R "$tmp/mbedtls-$VERSION/"{library,include,LICENSE} mbedtls/
echo "Fetched mbedTLS $VERSION"
