#!/bin/bash
# Renders the site GitHub Pages serves: iPhone lock screens by date, for each theme and
# week start, so an iPhone without a Mac can fetch today's image:
#   <out>/iphone/light-sun/2026-12-19.png
#
#   scripts/render-site.sh [out-dir] [days-back] [days-ahead]
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=${1:-site}
BACK=${2:-3}
AHEAD=${3:-70}
BIN=bin/Daymark.app/Contents/MacOS/daymark
[ -x "$BIN" ] || ./build.sh

mkdir -p "$OUT"
touch "$OUT/.nojekyll"
cp site-index.html "$OUT/index.html"

for theme in light dark; do
  for week in sun mon; do
    dir="$OUT/iphone/$theme-$week"
    mkdir -p "$dir"
    for ((i = -BACK; i <= AHEAD; i++)); do
      day=$(date -v"$(printf '%+d' "$i")"d +%Y-%m-%d)
      "$BIN" render --device iphone --date "$day" --theme "$theme" --week-start "$week" \
        --out "$dir/$day.png" >/dev/null
    done
  done
done
echo "rendered $(find "$OUT/iphone" -name '*.png' | wc -l | tr -d ' ') images into $OUT"
