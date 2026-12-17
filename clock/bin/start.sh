#!/bin/sh
# Copy the clock into RAM (/tmp) and run it from there, fully detached from KUAL,
# so it keeps running even when USB storage (/mnt/us) is unmounted.
SRC=/mnt/us/extensions/clock
RUN=/tmp/tableclock
rm -rf "$RUN"; mkdir -p "$RUN"
cp -r "$SRC/bin" "$SRC/fonts" "$RUN/"
[ -d "$SRC/holidays" ] && cp -r "$SRC/holidays" "$RUN/"
[ -f "$SRC/config.sh" ] && cp "$SRC/config.sh" "$RUN/"
if command -v setsid >/dev/null 2>&1; then
  setsid nohup /bin/sh "$RUN/bin/clock.sh" > "$SRC/clock.log" 2>&1 < /dev/null &
else
  nohup /bin/sh "$RUN/bin/clock.sh" > "$SRC/clock.log" 2>&1 < /dev/null &
fi
