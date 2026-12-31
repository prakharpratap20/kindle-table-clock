#!/bin/sh
# Watchdog for the table clock, started by start.sh. Once a minute it checks the
# clock is running and still updating (it writes the time to a heartbeat file each
# minute). If not, it restarts the clock. After more than 5 restarts in 30 minutes
# it gives up and brings back the normal Kindle UI rather than leave a stuck screen.
# It stops when the clock exits normally. Log: extensions/clock/watchdog.log
SRC=${SRC:-/mnt/us/extensions/clock}
STALE=240
echo $$ > /tmp/tableclock-watchdog.pid
log() { echo "$(date '+%m-%d %H:%M:%S') $*"; }
log "watchdog started"
restarts=""
while sleep "${WD_EVERY:-60}"; do
  [ -f /tmp/tableclock.exited ] && { log "clock exited normally; watchdog stopping"; exit 0; }
  pid=$(cat /tmp/tableclock.pid 2>/dev/null)
  beat=$(cat /tmp/tableclock.alive 2>/dev/null)
  if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
    [ -n "$beat" ] || continue
    age=$(( $(date +%s) - beat ))
    [ "$age" -lt "$STALE" ] && continue
    why="frozen (no heartbeat for ${age}s)"
  else
    why="not running"
  fi
  if [ ! -f "$SRC/bin/start.sh" ]; then log "clock $why, but $SRC is unavailable (USB?); waiting"; continue; fi
  now=$(date +%s); keep=""
  for t in $restarts; do [ $((now - t)) -lt 1800 ] && keep="$keep $t"; done
  restarts="$keep $now"
  for p in $(cat /tmp/tableclock.pids 2>/dev/null) $pid; do kill -9 "$p" 2>/dev/null; done
  if [ "$(echo $restarts | wc -w)" -gt 5 ]; then
    log "clock $why; too many restarts, giving up and starting the Kindle UI"
    touch /tmp/tableclock.exited
    echo 3 > /sys/class/graphics/fb0/rotate 2>/dev/null
    # the clock was stopped while reconnecting Wi-Fi (wifi_reconnect in clock.sh): turn it back on
    [ -f "$SRC/wifi_off" ] && lipc-set-prop com.lab126.cmd wirelessEnable 1 && rm -f "$SRC/wifi_off"
    lipc-set-prop com.lab126.powerd preventScreenSaver 0
    start lab126_gui 2>/dev/null || /etc/init.d/framework start 2>/dev/null
    exit 0
  fi
  log "clock $why; restarting"
  date +%s > /tmp/tableclock.alive.$$ && mv /tmp/tableclock.alive.$$ /tmp/tableclock.alive
  sh "$SRC/bin/start.sh"
done
