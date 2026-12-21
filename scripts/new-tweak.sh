#!/usr/bin/env bash
# Starts a new tweak from HelloSix. Usage: scripts/new-tweak.sh MyTweak [bundle-to-hook]
set -euo pipefail
cd "$(dirname "$0")/.."

name="${1:-}"; bundle="${2:-com.apple.springboard}"
[[ "$name" =~ ^[A-Za-z][A-Za-z0-9]*$ ]] || { echo "usage: $0 <Name, letters and digits> [bundle-to-hook]" >&2; exit 2; }
[ ! -e "$name" ] || { echo "$name already exists" >&2; exit 1; }

mkdir "$name"
lower="$(tr '[:upper:]' '[:lower:]' <<<"$name")"
for f in Makefile Tweak.x control; do
  sed -e "s/HelloSix/$name/g" -e "s/hellosix/$lower/g" "HelloSix/$f" > "$name/$f"
done
echo "{ Filter = { Bundles = ( \"$bundle\" ); }; }" > "$name/$name.plist"
echo "Created $name/. Edit $name/Tweak.x, then: cd $name && gmake package"
echo "It also needs iOS 6 style artwork before release: draw $name/icon.svg, then run scripts/make-icon.sh $name/icon.svg"
