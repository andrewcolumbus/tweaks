#!/usr/bin/env bash
# Checks that a .deb or a Mach-O binary will load on iOS 6.
# Usage: scripts/check-ios6.sh <file.deb | binary>
set -uo pipefail

[ $# -eq 1 ] && [ -f "$1" ] || { echo "usage: $0 <file.deb | binary>" >&2; exit 2; }
failed=0
check() { # description, command...
  local what="$1"; shift
  if "$@" >/dev/null 2>&1; then echo "  ok    $what"; else echo "  FAIL  $what"; failed=1; fi
}
# shellcheck disable=SC2329  # both are called through check()
has() { grep -qE -- "$2" <<<"$1"; }
# shellcheck disable=SC2329
lacks() { ! grep -qE -- "$2" <<<"$1"; }

# Public frameworks added in iOS 7, 8 and 9. A strong link to one stops the tweak loading.
NEWER='(AVKit|CloudKit|Contacts|ContactsUI|CoreAudioKit|CoreSpotlight|GameController|GameplayKit|HealthKit|HomeKit|JavaScriptCore|LocalAuthentication|MediaAccessibility|Metal|MetalKit|MetalPerformanceShaders|ModelIO|MultipeerConnectivity|NetworkExtension|NotificationCenter|Photos|PhotosUI|PushKit|ReplayKit|SafariServices|SceneKit|SpriteKit|VideoToolbox|WatchConnectivity|WebKit)'

check_binary() {
  local load sig min links
  basename "$1"
  load="$(otool -l "$1")"
  links="$(awk '/cmd LC_/{c=$2} $1=="name"&&(c=="LC_LOAD_DYLIB"||c=="LC_REEXPORT_DYLIB"){print $2}' <<<"$load")"
  sig="$(codesign -dvvv "$1" 2>&1)"
  min="$(awk '/LC_VERSION_MIN_IPHONEOS/{f=1} f&&$1=="version"{print $2; exit}' <<<"$load")"
  check "armv7 only" test "$(lipo -archs "$1" | xargs)" = armv7
  check "minimum iOS is 6.x or lower (${min:-not set})" test "${min%%.*}" -le 6
  check "no chained fixups" lacks "$load" 'LC_DYLD_CHAINED_FIXUPS|LC_DYLD_EXPORTS_TRIE'
  check "no __DATA_CONST segment" lacks "$load" '__DATA_CONST'
  check "classic lazy binding" has "$load" '__stub_helper'
  check "no frameworks newer than iOS 6" lacks "$links" "/System/Library/Frameworks/$NEWER\\.framework/"
  check "signed with a SHA-1 hash" has "$sig" 'sha1'
}

case "$1" in
  *.deb)
    tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
    members="$(ar -t "$1")"
    basename "$1"
    check "gzip packaging" has "$members" '^data\.tar\.gz/?$'
    ar -p "$1" "$(grep '^data\.tar' <<<"$members")" | tar -xf - -C "$tmp" || exit 1
    found=0
    while IFS= read -r f; do
      if file -b "$f" | grep -q Mach-O; then found=1; check_binary "$f"; fi
    done < <(find "$tmp" -type f)
    [ $found = 1 ] || { echo "  FAIL  no binaries in the package"; failed=1; } ;;
  *) check_binary "$1" ;;
esac

[ $failed = 0 ] && echo "PASS" || echo "NOT SAFE FOR iOS 6"
exit $failed
