#!/usr/bin/env bash
# Builds every tweak whose version isn't published yet, checks it, adds it to
# docs/debs and rebuilds the Cydia index. Commit and push docs/ to publish.
set -euo pipefail
cd "$(dirname "$0")/.."

mkdir -p docs/debs
for control in */control; do
  tweak="$(dirname "$control")"
  field() { sed -n "s/^$1: *//p" "$control"; }
  deb="$(field Package)_$(field Version)_$(field Architecture).deb"

  # A published version never changes: Cydia won't offer an update without a new number.
  if [ -e "docs/debs/$deb" ]; then
    echo "$tweak $(field Version) is already in the repo. To release changes, raise Version in $control."
    continue
  fi
  echo "Building $tweak $(field Version)"
  (cd "$tweak" && gmake clean package FINALPACKAGE=1)
  scripts/check-ios6.sh "$tweak/packages/$deb"
  cp "$tweak/packages/$deb" docs/debs/
done

echo "Packages in the repo:"
python3 scripts/build_index.py docs
