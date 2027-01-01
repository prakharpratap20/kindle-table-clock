#!/bin/sh
# Copy the clock into RAM (/tmp) and run it from there, fully detached from KUAL,
# so it keeps running even when USB storage (/mnt/us) is unmounted.
SRC=/mnt/us/extensions/clock
RUN=/tmp/tableclock
rm -rf "$RUN"; mkdir -p "$RUN"
cp -r "$SRC/bin" "$SRC/fonts" "$RUN/"
[ -d "$SRC/holidays" ] && cp -r "$SRC/holidays" "$RUN/"
[ -f "$SRC/config.sh" ] && cp "$SRC/config.sh" "$RUN/"
cat "$RUN/bin/"*.sh "$RUN/config.sh" 2>/dev/null | cksum | cut -d" " -f1 > "$RUN/version"      # which version this is, for the watchdog
rm -f /tmp/tableclock.exited
date +%s > /tmp/tableclock.alive.$$ && mv /tmp/tableclock.alive.$$ /tmp/tableclock.alive
detach() { # detach CMD... : run in the background, out of KUAL's or the caller's session
  if command -v setsid >/dev/null 2>&1; then setsid nohup "$@" < /dev/null &
  else nohup "$@" < /dev/null & fi
}
# Append mode, so a process left from the previous run can't write into the middle
# of the new log (that left a gap of zero bytes).
: > "$SRC/clock.log"
detach /bin/sh "$RUN/bin/clock.sh" >> "$SRC/clock.log" 2>&1
echo $! > /tmp/tableclock.pid
# The watchdog runs from its own copy (start.sh replaces $RUN); restart it if it
# isn't running or the extension has a newer version.
W=/tmp/tableclock-watchdog.sh
wpid=$(cat /tmp/tableclock-watchdog.pid 2>/dev/null)
if ! { [ -n "$wpid" ] && kill -0 "$wpid" 2>/dev/null && cmp -s "$SRC/bin/watchdog.sh" "$W"; }; then
  [ -n "$wpid" ] && kill "$wpid" 2>/dev/null
  cp "$SRC/bin/watchdog.sh" "$W"
  [ -f "$SRC/watchdog.log" ] && tail -n 200 "$SRC/watchdog.log" > "$W.log" && mv "$W.log" "$SRC/watchdog.log"
  detach /bin/sh "$W" >> "$SRC/watchdog.log" 2>&1
fi
