#!/bin/sh
# Render the clock's layout on a computer, without a Kindle.
# Runs the real clock.sh in PREVIEW mode with a stand-in for FBInk that records
# every drawing call, then draws those calls with Pillow.
# Usage: tools/preview.sh [rotation 0-3] [output.png]      (needs python3 + Pillow)
# PREVIEW_VIEW=time|calendar|weather|aqi|holidays renders that full-screen view.
set -e
HERE=$(cd "$(dirname "$0")" && pwd); ROOT=$(dirname "$HERE")
ROT=${1:-3}; OUT=${2:-preview-rot$ROT.png}
case "$ROT" in 1|3) W=1072; H=1448;; *) W=1448; H=1072;; esac
WORK=$(mktemp -d); trap 'rm -rf "$WORK"' EXIT
cp -r "$ROOT/clock/bin" "$ROOT/clock/fonts" "$ROOT/clock/holidays" "$ROOT/clock/config.sh" "$WORK/"
FBLOG="$WORK/calls.log" PREVIEW=1 PREVIEW_WEATHER=1 PREVIEW_ROT=$ROT DIR="$WORK" \
  FBINK="$HERE/fbink_stub.py" sh "$WORK/bin/clock.sh"
python3 "$HERE/emulate.py" "$WORK/calls.log" "$W" "$H" "$OUT"
