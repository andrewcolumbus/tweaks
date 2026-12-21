#!/usr/bin/env bash
# Installs the iOS 6.0 SDK into Theos.
#
# Theos ships nothing older than 9.3, which is wrong for iOS 6: classes such as
# NSURLRequest had moved between frameworks by then, and newer APIs compile
# without complaint, then crash. This SDK comes from a community archive, pinned
# by checksum. To use Apple's own copy instead, take iPhoneOS6.1.sdk from
# Xcode 4.6.3 (developer.apple.com/download/all) and set TARGET in ios6.mk.
set -euo pipefail
URL=https://media.githubusercontent.com/media/Un1q32/iphoneports-sdk/master/iPhoneOS6.0.sdk.tar.xz
SHA256=fe6014eb5d449ad60e6be7711f6415735a437c4f2c01099221d57750cf0a17fd
DEST="${THEOS:-$HOME/theos}/sdks/iPhoneOS6.0.sdk"

[ ! -e "$DEST" ] || { echo "Already installed: $DEST"; exit 0; }
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
archive="${1:-$tmp/sdk.tar.xz}"   # optional: an archive you already downloaded
[ -f "$archive" ] || curl -fL --progress-bar -o "$archive" "$URL"
echo "$SHA256  $archive" | shasum -a 256 -c - >/dev/null || { echo "Checksum mismatch, not installing" >&2; exit 1; }
mkdir "$tmp/x"
tar -xJf "$archive" -C "$tmp/x"
mv "$tmp/x/armv7s-apple-ios6" "$DEST"
echo "Installed $DEST"
