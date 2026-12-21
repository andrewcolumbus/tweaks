#!/usr/bin/env bash
# Turns a tweak's artwork into an iOS 6 icon: rounds the corners, then adds the gloss and bevel.
# Usage: scripts/make-icon.sh MyTweak/icon.svg [size] [out.png]
# The size is in pixels (default 114). The icon goes next to the SVG unless you name a file.
set -euo pipefail

svg="${1:-}"; size="${2:-114}"; out="${3:-${svg%.svg}.png}"
[[ "$svg" == *.svg && -f "$svg" && "$size" =~ ^[0-9]+$ ]] || {
  echo "usage: $0 <icon.svg> [size] [out.png]" >&2; exit 2; }
chrome="${CHROME:-/Applications/Google Chrome.app/Contents/MacOS/Google Chrome}"
[ -x "$chrome" ] || { echo "Google Chrome draws the SVG. Install it, or set CHROME to its path." >&2; exit 1; }

tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
cp "$svg" "$tmp/art.svg"
# Drawn at 114 units and 8 times the size, then scaled down once so that edges stay clean.
cat > "$tmp/icon.html" <<'HTML'
<!DOCTYPE html>
<style>
html, body { margin: 0; background: transparent; }
div { position: absolute; left: 0; top: 0; width: 114px; height: 114px; border-radius: 20px; }
#icon { zoom: 4; overflow: hidden; }
img { display: block; width: 114px; height: 114px; }
#gloss { left: -43px; top: -146px; width: 200px; height: 200px; border-radius: 50%;
  background: linear-gradient(rgba(255,255,255,.52) 73%, rgba(255,255,255,.12)); }
#bevel { box-shadow: inset 0 2px 1px rgba(255,255,255,.5), inset 0 -2px 2px rgba(0,0,0,.28),
  inset 0 0 0 1px rgba(0,0,0,.16); }
</style>
<div id="icon"><img src="art.svg"><div id="gloss"></div><div id="bevel"></div></div>
HTML
"$chrome" --headless=new --disable-gpu --hide-scrollbars --user-data-dir="$tmp/profile" \
  --default-background-color=00000000 --force-device-scale-factor=2 --window-size=456,456 \
  --screenshot="$tmp/big.png" "file://$tmp/icon.html" >/dev/null 2>&1 || true
[ -s "$tmp/big.png" ] || { echo "Chrome could not draw $svg" >&2; exit 1; }
sips -z "$size" "$size" "$tmp/big.png" --out "$tmp/icon.png" >/dev/null
cp "$tmp/icon.png" "$out"
echo "Wrote $out (${size}x${size})"
