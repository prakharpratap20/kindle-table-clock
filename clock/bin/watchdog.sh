#!/bin/sh
# Watchdog for the table clock, started by start.sh. Twice a minute it checks the
# clock is running and still updating (it writes the time to a heartbeat file each
# minute). If not, it restarts the clock, and keeps the end of its log here.
# A version that ran well for 10 minutes is kept in extensions/clock/good; if the clock
# fails 3 times in 30 minutes with another version, that one comes back. After more than
# 5 restarts in 30 minutes it gives up and brings back the normal Kindle UI rather than
# leave a stuck screen. It stops when the clock exits normally. Log: extensions/clock/watchdog.log
# The smaller problems are handled by the clock itself: see watch_over in clock.sh.
SRC=${SRC:-/mnt/us/extensions/clock}
RUN=/tmp/tableclock
GOOD=$SRC/good
STALE=180
CHARGER=/sys/devices/system/wario_charger/wario_charger0
WELL=${WD_WELL:-20}         # checks in a row that make a version a good one
echo $$ > /tmp/tableclock-watchdog.pid
log() { echo "$(date '+%m-%d %H:%M:%S') $*"; }
name() { cat "$1/version" 2>/dev/null || echo "(unknown)"; }

charge() { # charge normally again, if the clock had limited it (limit_charge in clock.sh)
  [ -f "$SRC/charge_limited" ] && echo 1 > "$CHARGER/allow_charging" && rm -f "$SRC/charge_limited"
}
keep_good() { # the running version works: keep a copy, if it isn't there yet
  [ -d "$SRC/bin" ] && [ -f "$RUN/bin/start.sh" ] && [ -f "$RUN/version" ] || return
  cmp -s "$RUN/version" "$GOOD/version" && return
  rm -rf "$GOOD.new"; mkdir -p "$GOOD.new" || return
  for f in bin fonts holidays config.sh; do
    [ ! -e "$RUN/$f" ] || cp -r "$RUN/$f" "$GOOD.new/" || { log "could not keep a copy of this version"; rm -rf "$GOOD.new"; return; }
  done
  cp "$RUN/version" "$GOOD.new/version" && rm -rf "$GOOD" && mv "$GOOD.new" "$GOOD" && log "version $(name "$GOOD") works: kept a copy"
}
go_back() { # put the last good version back; fails if there is none or it is the one that failed
  [ -f "$GOOD/version" ] && [ -f "$GOOD/bin/start.sh" ] || return 1
  [ -f "$SRC/bin/start.sh" ] && cmp -s "$RUN/version" "$GOOD/version" && return 1
  log "version $(name "$RUN") keeps failing; going back to $(name "$GOOD")"
  charge      # that version may not know about the limit
  for f in bin fonts holidays config.sh; do [ ! -e "$GOOD/$f" ] || cp -r "$GOOD/$f" "$SRC/"; done      # sync_version stays, so the bad version isn't fetched again
}

log "watchdog started"
restarts=""; well=0; was=""
while sleep "${WD_EVERY:-30}"; do
  [ -f /tmp/tableclock.exited ] && { log "clock exited normally; watchdog stopping"; exit 0; }
  # the clock keeps the battery above 50%; if it doesn't, charge
  if [ -f "$SRC/charge_limited" ]; then for c in /sys/class/power_supply/*/capacity; do
    [ -f "$c" ] && [ "$(cat "$c")" -lt 50 ] 2>/dev/null && charge && log "battery below 50%; charging normally"
  done; fi
  pid=$(cat /tmp/tableclock.pid 2>/dev/null)
  beat=$(cat /tmp/tableclock.alive 2>/dev/null)
  if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
    [ -n "$beat" ] || continue
    age=$(( $(date +%s) - beat ))
    if [ "$age" -lt "$STALE" ]; then
      [ "$pid" = "$was" ] || { was=$pid; well=0; }
      well=$((well + 1)); [ "$well" -eq "$WELL" ] && keep_good
      continue
    fi
    why="frozen (no heartbeat for ${age}s)"
  else
    why="not running"
  fi
  if [ ! -d "$SRC" ] || { [ ! -f "$SRC/bin/start.sh" ] && [ ! -d "$GOOD" ]; }; then log "clock $why, but $SRC is unavailable (USB?); waiting"; continue; fi
  now=$(date +%s); keep=""
  for t in $restarts; do [ $((now - t)) -lt 1800 ] && keep="$keep $t"; done
  restarts="$keep $now"; n=$(echo $restarts | wc -w)
  for p in $(cat /tmp/tableclock.pids 2>/dev/null) $pid; do kill -9 "$p" 2>/dev/null; done
  if [ "$n" -gt 5 ]; then
    log "clock $why; too many restarts, giving up and starting the Kindle UI"
    touch /tmp/tableclock.exited
    echo 3 > /sys/class/graphics/fb0/rotate 2>/dev/null
    # the clock was stopped while reconnecting Wi-Fi (wifi_reconnect in clock.sh): turn it back on
    [ -f "$SRC/wifi_off" ] && lipc-set-prop com.lab126.cmd wirelessEnable 1 && rm -f "$SRC/wifi_off"
    charge
    lipc-set-prop com.lab126.powerd preventScreenSaver 0
    start lab126_gui 2>/dev/null || /etc/init.d/framework start 2>/dev/null
    exit 0
  fi
  log "clock $why; restarting. The end of its log:"
  tail -n 8 "$SRC/clock.log" 2>/dev/null | sed 's/^/    | /'      # start.sh empties it
  if [ "$n" -ge 3 ] || [ ! -f "$SRC/bin/start.sh" ]; then go_back; fi
  date +%s > /tmp/tableclock.alive.$$ && mv /tmp/tableclock.alive.$$ /tmp/tableclock.alive
  sh "$SRC/bin/start.sh"
done
