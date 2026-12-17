#!/bin/sh
# Kindle Table Clock: a full-screen e-ink clock with date, weather, air quality
# and a month calendar for jailbroken Kindles. Runs from /tmp/tableclock
# (start.sh copies it there so USB mass storage can't pull files from under it).
#
# Settings live in config.sh next to this extension; the values below are only
# defaults used when config.sh doesn't set them.
TZ="UTC0"; LAT=51.51; LON=-0.13         # time zone and weather location
AQI_SCALE=us                             # india | us | off
H24=0                                    # 1 = 24-hour clock
HOLIDAYS=off                             # a list in holidays/ (e.g. india), or off
WEATHER_EVERY=900                        # seconds between weather checks
FLASH_EVERY=30                           # full flashing refresh every N minutes
LONGPRESS=900                            # ms a press must last to rotate
# Framebuffer rotation: 3 = portrait (upright), 0 = landscape, 1 = portrait
# upside down, 2 = landscape flipped. A long press steps 3 -> 0 -> 1 -> 2.

DIR=${DIR:-/tmp/tableclock}
[ -f "$DIR/config.sh" ] && . "$DIR/config.sh"
export TZ

SRC=/mnt/us/extensions/clock
FBINK=${FBINK:-/mnt/us/libkh/bin/fbink}
[ -x "$FBINK" ] || FBINK=$(command -v fbink)
BEBAS=$DIR/fonts/BebasNeue-Regular.ttf
REG=$DIR/fonts/Outfit-Regular.ttf
MED=$DIR/fonts/Outfit-Medium.ttf
SEMI=$DIR/fonts/Outfit-SemiBold.ttf
STOP=/tmp/tableclock.stop
ROTFLAG=/tmp/tableclock.rotate
WEATHER=$DIR/weather
DRAWN=$DIR/drawn
PIDS=""

log() { echo "$(date +%H:%M:%S) $*"; }

# ---- Drawing primitives (all draw without refreshing; refresh() shows them) --
W=1072; H=1448
# txt FONT PX TOP LEFT RIGHT ALIGN(l|c) TEXT [white]
txt() {
  _c=""; [ "$6" = c ] && _c=-m
  _w=""; [ "$8" = white ] && _w="-C WHITE -O"
  "$FBINK" -q -b $_c $_w -t regular="$1",px=$2,top=$3,left=$4,right=$5 "$7"
}
# box TOP LEFT WIDTH HEIGHT COLOR(BLACK|WHITE)
box() { "$FBINK" -q -b -B "$5" -k top=$1,left=$2,width=$3,height=$4; }
img() { "$FBINK" -q -b -g file="$1",x=$2,y=$3; }
refresh() { # refresh [flash] [top left width height]
  _f=""; [ "$1" = flash ] && { _f=-f; shift; }
  if [ $# -eq 4 ]; then "$FBINK" -q $_f -s top=$1,left=$2,width=$3,height=$4
  else "$FBINK" -q $_f -s; fi
}

num() { _n=$1; while [ "${_n#0}" != "$_n" ] && [ ${#_n} -gt 1 ]; do _n=${_n#0}; done; echo "$_n"; }

# ---- Orientation --------------------------------------------------------------
ROT=3
if [ -f "$SRC/rotation" ]; then ROT=$(cat "$SRC/rotation")
elif [ "$(cat "$SRC/orientation" 2>/dev/null)" = landscape ]; then ROT=0; fi
case "$ROT" in 0|1|2|3) ;; *) ROT=3;; esac
[ -n "$PREVIEW_ROT" ] && ROT=$PREVIEW_ROT
apply_orientation() {
  case "$ROT" in 1|3) ORIENT=portrait; W=1072; H=1448;; *) ORIENT=landscape; W=1448; H=1072;; esac
  [ -n "$PREVIEW" ] && return
  echo "$ROT" > /tmp/tableclock.rot
  echo "$ROT" > /sys/class/graphics/fb0/rotate 2>/dev/null || log "could not set rotation $ROT"
  echo "$ROT" > "$SRC/rotation" 2>/dev/null
  log "rotation $ROT $ORIENT (fb=$(cat /sys/class/graphics/fb0/rotate 2>/dev/null))"
}

# ---- Layout -------------------------------------------------------------------
layout() {
  # Calendar rows this month (4-6) decide how tall the content is.
  _y=$(date +%Y); _m=$(num "$(date +%m)")
  ROWS=$(( ($(dow "$_y" "$_m" 1) + $(mdays "$_y" "$_m") + 6) / 7 ))
  if [ "$ORIENT" = portrait ]; then
    TL=0; TR=$W
    TP=540; TTOP=0; DTOP=440; DPX=62               # time, date line (with AM/PM)
    WTOP=540; WPX=100; WDTOP=655; WDPX=46; ATOP=712 # weather main, details, AQI
    R1=800                                         # divider
    CELL=140; CX=$(( (W - 7 * CELL) / 2 ))         # calendar, centred, full width
    CHEAD=835; CHPX=52; CDOW=910; CDPX=40; CROW=965; CRH=80; CNPX=60; TODAY=72
    bot=$(( CROW + ROWS * CRH - (CRH - CNPX) / 2 - 14 ))
    HPX=40; HTOP=$(( CROW + ROWS * CRH + 22 ))      # next-holiday line
    [ -f "$HOLFILE" ] && bot=$(( HTOP + HPX * 3 / 4 ))
    top=$(( TTOP + TP * 166 / 1000 ))
    d=$(( (H - (bot - top)) / 2 - top ))
    for v in TTOP DTOP WTOP WDTOP ATOP R1 CHEAD CDOW CROW HTOP; do eval "$v=\$(( $v + d ))"; done
  else
    TL=0; TR=$(( W / 2 ))
    TP=420; TTOP=0; DTOP=345; DPX=48
    WTOP=430; WPX=88; WDTOP=535; WDPX=40; ATOP=590
    CELL=98; CX=$(( W / 2 + (W / 2 - 7 * CELL) / 2 ))
    CHEAD=0; CHPX=50; CDOW=72; CDPX=38; CROW=130; CRH=100; CNPX=56; TODAY=84
    # each half centred vertically on its own
    top=$(( TTOP + TP * 166 / 1000 )); bot=$(( ATOP + WDPX * 3 / 4 ))
    d=$(( (H - (bot - top)) / 2 - top ))
    for v in TTOP DTOP WTOP WDTOP ATOP; do eval "$v=\$(( $v + d ))"; done
    bot=$(( CROW + ROWS * CRH - (CRH - CNPX) / 2 - 9 ))
    HPX=36; HTOP=$(( CROW + ROWS * CRH + 18 ))
    [ -f "$HOLFILE" ] && bot=$(( HTOP + HPX * 3 / 4 ))
    top=$(( CHEAD + CHPX * 17 / 100 ))
    d=$(( (H - (bot - top)) / 2 - top ))
    for v in CHEAD CDOW CROW HTOP; do eval "$v=\$(( $v + d ))"; done
  fi
}
center() { echo $(( TL + (TR - TL) / 2 )); }

# ---- Time + date (AM/PM lives in the date line so the digits stay centred) -------
draw_time() {
  if [ "$H24" = 1 ]; then hh=$(date +%H); ap=""; else hh=$(num "$(date +%I)"); ap="  ·  $(date +%p)"; fi
  mm=$(date +%M)
  T="$hh:$mm"
  box "$TTOP" "$TL" $(( TR - TL )) $(( DTOP + DPX - TTOP + 10 )) WHITE
  txt "$BEBAS" "$TP" "$TTOP" "$TL" $(( W - TR )) c "$T"
  txt "$REG" "$DPX" "$DTOP" "$TL" $(( W - TR )) c "$(date '+%A, ')$(num "$(date +%d)")$(date '+ %B')$ap"
}
refresh_time() { refresh "$TTOP" "$TL" $(( TR - TL )) $(( DTOP + DPX - TTOP + 10 )); }
# ---- Weather --------------------------------------------------------------------
fetch() {
  if command -v curl >/dev/null 2>&1; then curl -s -m 25 "$1"
  else wget -q -T 25 -O - "$1"; fi
}
round() { awk -v v="$1" 'BEGIN{ if (v == "") exit; printf "%d", (v < 0) ? v - 0.5 : v + 0.5 }'; }
# arr JSON-SECTION KEY -> comma list of the array values (quotes removed)
arr() { echo "$1" | sed -n "s/.*\"$2\":\[\([^]]*\)\].*/\1/p" | tr -d '"'; }
nth() { echo "$1" | cut -d, -f"$2"; }
# key=value lines; values are filtered to safe characters before saving
kv() { printf "%s='%s'\n" "$1" "$(echo "$2" | tr -cd 'A-Za-z0-9.% -')"; }
# Indian (CPCB) AQI from 24 h average PM2.5 and PM10
india_aqi() {
  awk -v p="$1" -v q="$2" '
    function sub_i(c, b,  i, n, lo, hi, alo, ahi) {
      n = split(b, x, " ")
      for (i = 1; i <= n; i += 4) { lo = x[i]; hi = x[i+1]; alo = x[i+2]; ahi = x[i+3]
        if (c <= hi) return alo + (c - lo) * (ahi - alo) / (hi - lo) }
      return 500 }
    BEGIN {
      a = sub_i(p, "0 30 0 50 30 60 50 100 60 90 100 200 90 120 200 300 120 250 300 400 250 380 400 500")
      b = sub_i(q, "0 50 0 50 50 100 50 100 100 250 100 200 250 350 200 300 350 430 300 400 430 510 400 500")
      v = (a > b) ? a : b; if (v > 500) v = 500; printf "%d", v + 0.5 }'
}
aqi_cat() {
  if [ "$1" -le 50 ]; then echo Good; elif [ "$1" -le 100 ]; then echo Satisfactory
  elif [ "$1" -le 200 ]; then echo Moderate; elif [ "$1" -le 300 ]; then echo Poor
  elif [ "$1" -le 400 ]; then echo "Very Poor"; else echo Severe; fi
}
us_cat() {
  if [ "$1" -le 50 ]; then echo Good; elif [ "$1" -le 100 ]; then echo Moderate
  elif [ "$1" -le 150 ]; then echo "Unhealthy for some"; elif [ "$1" -le 200 ]; then echo Unhealthy
  elif [ "$1" -le 300 ]; then echo "Very Unhealthy"; else echo Hazardous; fi
}
avg() { echo "$1" | tr ',' '\n' | awk '$1 != "" && $1 != "null" { s += $1; n++ } END { if (n) printf "%.1f", s / n }'; }

update_weather() {
  url="http://api.open-meteo.com/v1/forecast?latitude=$LAT&longitude=$LON&current=temperature_2m,weather_code,relative_humidity_2m&daily=temperature_2m_max,temperature_2m_min&forecast_days=1&timezone=auto"
  j=$(fetch "$url" 2>/dev/null)
  cur=${j#*\"current\":\{}; cur=${cur%%\}*}
  t=$(echo "$cur" | sed -n 's/.*"temperature_2m":\([-0-9.]*\).*/\1/p')
  [ -n "$t" ] || { log "weather fetch failed"; return 1; }
  dy=${j#*\"daily\":\{}; dy=${dy%%\}*}
  dmax=$(arr "$dy" temperature_2m_max); dmin=$(arr "$dy" temperature_2m_min)
  {
    kv T "$(round "$t")"
    kv C "$(echo "$cur" | sed -n 's/.*"weather_code":\([0-9]*\).*/\1/p')"
    kv HU "$(round "$(echo "$cur" | sed -n 's/.*"relative_humidity_2m":\([0-9.]*\).*/\1/p')")"
    kv HI "$(round "$(nth "$dmax" 1)")"; kv LO "$(round "$(nth "$dmin" 1)")"
    if [ "$AQI_SCALE" != off ]; then
      aq=$(fetch "http://air-quality-api.open-meteo.com/v1/air-quality?latitude=$LAT&longitude=$LON&current=us_aqi&hourly=pm2_5,pm10&past_hours=24&forecast_hours=1&timezone=auto" 2>/dev/null)
      aqh=${aq#*\"hourly\":\{}; aqh=${aqh%%\}*}
      aqc=${aq#*\"current\":\{}; aqc=${aqc%%\}*}
      p25=$(avg "$(arr "$aqh" pm2_5)"); p10=$(avg "$(arr "$aqh" pm10)")
      if [ "$AQI_SCALE" = india ] && [ -n "$p25" ] && [ -n "$p10" ]; then
        v=$(india_aqi "$p25" "$p10"); c=$(aqi_cat "$v")
      else
        v=$(echo "$aqc" | sed -n 's/.*"us_aqi":\([0-9]*\).*/\1/p'); [ -n "$v" ] && c=$(us_cat "$v")
      fi
      [ -n "$v" ] && { kv AQI "$v"; kv AQICAT "$c"; [ -n "$p25" ] && kv PM25 "$(round "$p25")"; }
    fi
  } > "$WEATHER.tmp" || return 1
  # Only replace the file (which triggers a redraw) when a value actually changed.
  if [ -f "$WEATHER" ] && [ "$(cat "$WEATHER.tmp")" = "$(cat "$WEATHER")" ]; then
    rm -f "$WEATHER.tmp"; log "weather unchanged"
  else
    mv "$WEATHER.tmp" "$WEATHER"; log "weather ${t}C aqi=${v:-?} (changed)"
  fi
}
weather_loop() { while [ ! -f "$STOP" ]; do update_weather; sleep "$WEATHER_EVERY"; done; }
condition() { # long name, for the main line
  case "$1" in
    0) echo "Clear";; 1) echo "Mainly clear";; 2) echo "Partly cloudy";; 3) echo "Overcast";;
    45|48) echo "Fog";; 51|53|55|56|57) echo "Drizzle";; 61|63|65|66|67) echo "Rain";;
    71|73|75|77) echo "Snow";; 80|81|82) echo "Showers";; 85|86) echo "Snow showers";;
    95|96|99) echo "Thunderstorm";; *) echo "—";;
  esac
}
load_weather() {
  T=""; AQI=""; PM25=""
  [ -f "$WEATHER" ] && . "$WEATHER"
}
draw_weather() {
  load_weather
  if [ -n "$T" ]; then
    main="${T}°  $(condition "$C")"
    det="H ${HI}°  ·  L ${LO}°  ·  Humidity ${HU}%"
  else
    main="--°"; det="Weather needs Wi-Fi"
  fi
  txt "$MED" "$WPX" "$WTOP" "$TL" $(( W - TR )) c "$main"
  txt "$REG" "$WDPX" "$WDTOP" "$TL" $(( W - TR )) c "$det"
  if [ -n "$AQI" ]; then
    aqt="AQI $AQI  ·  $AQICAT"; [ -n "$PM25" ] && aqt="$aqt  ·  PM2.5 $PM25"
    txt "$MED" "$WDPX" "$ATOP" "$TL" $(( W - TR )) c "$aqt"
  fi
}

# ---- Calendar -------------------------------------------------------------------
dow() { # day of week (0=Sun) for Y M D, Sakamoto's method
  _y=$1; _m=$2; _d=$3
  [ "$_m" -lt 3 ] && _y=$((_y - 1))
  _t=$(echo "0 3 2 5 0 3 5 1 4 6 2 4" | cut -d' ' -f"$_m")
  echo $(( (_y + _y/4 - _y/100 + _y/400 + _t + _d) % 7 ))
}
mdays() {
  case "$2" in 1|3|5|7|8|10|12) echo 31;; 4|6|9|11) echo 30;;
    *) if [ $(($1 % 4)) -eq 0 ] && { [ $(($1 % 100)) -ne 0 ] || [ $(($1 % 400)) -eq 0 ]; }; then echo 29; else echo 28; fi;;
  esac
}
# ---- Holidays (a dot under each one, and a line for the next) ----------------------
HOLFILE=$DIR/holidays/$HOLIDAYS.txt
jdn() { # day number for Y M D, for counting the days between dates
  _a=$(( (14 - $2) / 12 )); _y=$(( $1 + 4800 - _a )); _m=$(( $2 + 12 * _a - 3 ))
  echo $(( $3 + (153 * _m + 2) / 5 + 365 * _y + _y / 4 - _y / 100 + _y / 400 - 32045 ))
}
is_holiday() { grep -q "^$(printf '%04d-%02d-%02d' "$1" "$2" "$3") " "$HOLFILE"; }
draw_holiday() {
  k=$(printf '%04d-%02d-%02d' "$Y" "$M" "$D")
  line=$(grep '^[0-9]' "$HOLFILE" | sort | awk -v k="$k" '$1 >= k { print; exit }')
  if [ -z "$line" ]; then
    t="Holiday list needs updating"
  else
    hd=${line%% *}; name=${line#* }
    hy=${hd%%-*}; hm=${hd#*-}; hm=$(num "${hm%-*}"); hdd=$(num "${hd##*-}")
    n=$(( $(jdn "$hy" "$hm" "$hdd") - $(jdn "$Y" "$M" "$D") ))
    wd=$(echo "Sun Mon Tue Wed Thu Fri Sat" | cut -d' ' -f$(( $(dow "$hy" "$hm" "$hdd") + 1 )))
    mn=$(echo "Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec" | cut -d' ' -f"$hm")
    case $n in 0) t="Today  ·  $name";; 1) t="Tomorrow  ·  $name";;
      *) t="$name  ·  $wd $hdd $mn  ·  in $n days";; esac
  fi
  txt "$MED" "$HPX" "$HTOP" "$CX" $(( W - CX - CELL * 7 )) c "$t"
}

draw_calendar() {
  Y=$(date +%Y); M=$(num "$(date +%m)"); D=$(num "$(date +%d)")
  cw=$(( CELL * 7 ))
  txt "$SEMI" "$CHPX" "$CHEAD" "$CX" $(( W - CX - cw )) c "$(date +'%B %Y' | tr a-z A-Z)"
  i=0
  for n in S M T W T F S; do
    x=$(( CX + i * CELL ))
    txt "$MED" "$CDPX" "$CDOW" "$x" $(( W - x - CELL )) c "$n"
    i=$((i + 1))
  done
  first=$(dow "$Y" "$M" 1); last=$(mdays "$Y" "$M")
  d=1; slot=$first; px=$CNPX
  while [ $d -le "$last" ]; do
    col=$(( slot % 7 )); row=$(( slot / 7 ))
    x=$(( CX + col * CELL )); y=$(( CROW + row * CRH ))
    ty=$(( y + (CRH - px) / 2 ))
    if [ $d -eq "$D" ]; then
      s=$TODAY
      img "$DIR/fonts/today/$ORIENT-$d.png" $(( x + (CELL - s) / 2 )) $(( y + (CRH - s) / 2 ))
    else
      txt "$REG" "$px" "$ty" "$x" $(( W - x - CELL )) c "$d"
      [ -f "$HOLFILE" ] && is_holiday "$Y" "$M" "$d" &&
        box $(( y + CRH / 2 + CNPX / 2 + 8 )) $(( x + CELL / 2 - 4 )) 8 8 BLACK
    fi
    d=$((d + 1)); slot=$((slot + 1))
  done
  [ -f "$HOLFILE" ] && draw_holiday
}

# ---- Full screen ------------------------------------------------------------------
draw_all() {
  layout
  box 0 0 "$W" "$H" WHITE
  draw_time
  draw_weather
  if [ "$ORIENT" = portrait ]; then box "$R1" 70 $(( W - 140 )) 3 BLACK
  else box 100 $(( W / 2 - 1 )) 3 $(( H - 200 )) BLACK; fi
  draw_calendar
  touch "$DRAWN"
}

# ---- Touch input --------------------------------------------------------------------
readev() { # print "type code value" for one 16-byte input_event from fd 3
  if [ "$OD" = 1 ]; then set -- $(dd bs=16 count=1 <&3 2>/dev/null | od -An -tu2)
  else set -- $(dd bs=16 count=1 <&3 2>/dev/null | hexdump -v -e '8/2 "%u " "\n"'); fi
  # type code value, then time in ms (seconds kept mod 100000 to fit 32-bit maths)
  [ $# -ge 8 ] && echo "$5 $6 $7 $(( ($1 + $2 * 65536) % 100000 * 1000 + ($3 + $4 * 65536) / 1000 ))"
}
on_tap() { # $1,$2 raw touch position, $3 press duration in ms
  tx=$1; ty=$2; held=$3
  log "touch raw=$tx,$ty held=${held}ms"
  if [ "$held" -ge "$LONGPRESS" ]; then   # long press anywhere -> rotate
    touch "$ROTFLAG"; seen=""; return
  fi
  now=$(date +%s); [ $((now - START)) -ge 10 ] || return
  keep=""
  for t in $seen; do [ $((now - t)) -lt 5 ] && keep="$keep $t"; done
  case " $keep " in *" $now "*) ;; *) keep="$keep $now";; esac
  seen=$keep
  [ $(echo $seen | wc -w) -ge 3 ] && { log "exit gesture"; touch "$STOP"; }
}
touch_loop() {
  exec 3< "$1"
  tx=0; ty=0; down=0; t0=0; seen=""
  while [ ! -f "$STOP" ]; do
    ev=$(readev) || continue
    [ -n "$ev" ] || { sleep 1; continue; }
    set -- $ev
    if [ $down = 0 ]; then
      case "$1:$2:$3" in 1:330:0|3:57:65535) ;;            # release events: not a press
        3:53:*|3:0:*|3:54:*|3:1:*|1:330:*|3:57:*) down=1; t0=$4;; esac
    fi
    case "$1:$2" in
      3:53|3:0) tx=$3;;
      3:54|3:1) ty=$3;;
      1:330|3:57)
        if { [ "$1:$2" = 1:330 ] && [ "$3" = 0 ]; } || { [ "$1:$2" = 3:57 ] && [ "$3" = 65535 ]; }; then
          if [ $down = 1 ]; then
            held=$(( $4 - t0 )); [ $held -lt 0 ] && held=0
            on_tap $tx $ty $held; down=0
          fi
        fi;;
    esac
  done
}

# ---- Preview mode (used on the Mac to render the layout) -----------------------------
if [ -n "$PREVIEW" ]; then
  apply_orientation; [ -n "$PREVIEW_WEATHER" ] && update_weather >&2; draw_all; refresh; exit 0
fi

# ---- Main -----------------------------------------------------------------------------
cleanup() {
  log "stopping"
  for p in $PIDS; do kill "$p" 2>/dev/null; done
  rm -f "$STOP" "$ROTFLAG"
  echo 3 > /sys/class/graphics/fb0/rotate 2>/dev/null
  lipc-set-prop com.lab126.powerd preventScreenSaver 0
  start lab126_gui 2>/dev/null || /etc/init.d/framework start 2>/dev/null
  exit 0
}

log "start"
rm -f "$STOP" "$ROTFLAG"

# At boot, let the Kindle UI finish loading first (its loading bar would draw
# over the clock): wait until the device has been up for 120 s.
up=$(cut -d. -f1 /proc/uptime)
if [ "$up" -lt 120 ]; then log "boot: waiting $((120 - up))s"; sleep $((120 - up)); fi

# Stopping the UI sends SIGTERM to processes it launched; ignore it meanwhile.
trap '' TERM HUP
lipc-set-prop com.lab126.powerd preventScreenSaver 1
stop otaupd 2>/dev/null
log "stopping UI"
stop lab126_gui
sleep 5
trap cleanup INT TERM
log "UI stopped"

TOUCHDEV=""
for h in /sys/class/input/event*; do
  case "$(cat "$h/device/name" 2>/dev/null)" in
    *[Tt]ouch*|*zforce*|*cyttsp*|*pt_mt*|*elan*|*[Cc]ypress*) TOUCHDEV=/dev/input/$(basename "$h");;
  esac
done
if echo x | od -An -tu2 >/dev/null 2>&1; then OD=1; else OD=0; fi
log "touch device: $TOUCHDEV (od=$OD)"
START=$(date +%s)
[ -n "$TOUCHDEV" ] && { touch_loop "$TOUCHDEV" & PIDS="$PIDS $!"; }
weather_loop & PIDS="$PIDS $!"

apply_orientation
sleep 2   # give the first weather fetch a moment
draw_all; refresh flash
lastmin=$(date +%H%M); lastday=$(date +%d); n=0
while [ ! -f "$STOP" ]; do
  if [ -f "$ROTFLAG" ]; then
    rm -f "$ROTFLAG"
    ROT=$(( (ROT + 1) % 4 ))
    apply_orientation; draw_all; refresh flash
  fi
  now=$(date +%H%M)
  if [ "$now" != "$lastmin" ]; then
    lastmin=$now; n=$((n + 1))
    if [ "$(date +%d)" != "$lastday" ] || [ $((n % FLASH_EVERY)) -eq 0 ]; then
      lastday=$(date +%d); draw_all; refresh flash
    elif [ "$WEATHER" -nt "$DRAWN" ]; then
      draw_all; refresh
    else
      draw_time; refresh_time
    fi
  elif [ "$WEATHER" -nt "$DRAWN" ]; then
    draw_all; refresh
  fi
  sleep 1
done
cleanup
