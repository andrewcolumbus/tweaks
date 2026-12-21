#!/usr/bin/env bash
# Builds the tweaks you name, or all of them, if their version isn't published yet. Checks each,
# adds it to docs/debs and rebuilds the Cydia index and site. Commit and push docs/ to publish.
# Usage: scripts/build-repo.sh [Tweak...]
set -euo pipefail
cd "$(dirname "$0")/.."

mkdir -p docs/debs
[ $# -gt 0 ] || { set -- */control; set -- "${@%/control}"; }
for tweak in "$@"; do
  control="$tweak/control"
  [ -f "$control" ] || { echo "There is no tweak called $tweak." >&2; exit 2; }
  field() { sed -n "s/^$1: *//p" "$control"; }
  [[ "$(field Version)" =~ ^[1-9] ]] || {
    echo "$tweak is version $(field Version), but versions here start at 1.0. Change it in $control." >&2
    exit 1; }
  deb="$(field Package)_$(field Version)_$(field Architecture).deb"

  # A published version never changes: Cydia won't offer an update without a new number.
  if [ -e "docs/debs/$deb" ]; then
    echo "$tweak $(field Version) is already in the repo. To release changes, raise Version in $control."
    continue
  fi
  [ -f "$tweak/icon.png" ] || {
    echo "$tweak has no artwork. Draw $tweak/icon.svg, then run scripts/make-icon.sh $tweak/icon.svg" >&2
    exit 1; }
  echo "Building $tweak $(field Version)"
  (cd "$tweak" && gmake clean package FINALPACKAGE=1)
  # A null.mk package has only install scripts, so there is no binary to check.
  grep -qs '/null\.mk' "$tweak/Makefile" || scripts/check-ios6.sh "$tweak/packages/$deb"
  cp "$tweak/packages/$deb" docs/debs/
done

echo "Packages in the repo:"
python3 scripts/build_index.py docs
