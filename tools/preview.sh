#!/bin/sh
# Render the clock's layout on a computer, without a Kindle.
# Runs the real clock.sh in PREVIEW mode with a stand-in for FBInk that records
# every drawing call, then draws those calls with Pillow.
# Usage: tools/preview.sh [output.png]      (needs python3 + Pillow)
# PREVIEW_VIEW=time|calendar|weather|aqi|holidays renders that full-screen view.
set -e
HERE=$(cd "$(dirname "$0")" && pwd); ROOT=$(dirname "$HERE")
OUT=${1:-preview.png}
WORK=$(mktemp -d); trap 'rm -rf "$WORK"' EXIT
cp -r "$ROOT/clock/bin" "$ROOT/clock/fonts" "$ROOT/clock/holidays" "$ROOT/clock/config.sh" "$WORK/"
[ -d "$ROOT/device/logos" ] && cp -r "$ROOT/device/logos" "$WORK/fonts/"
FBLOG="$WORK/calls.log" PREVIEW=1 PREVIEW_WEATHER=1 DIR="$WORK" \
  FBINK="$HERE/fbink_stub.py" sh "$WORK/bin/clock.sh"
python3 "$HERE/emulate.py" "$WORK/calls.log" 1448 1072 "$OUT"
