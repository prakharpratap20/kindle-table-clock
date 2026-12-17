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
SYNC_HOST=""                             # computer to fetch updates from (ip:port), or empty
SYNC_KEY=""                              # shared secret that signs those updates
SYNC_EVERY=60                            # seconds between update checks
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
RESTART=/tmp/tableclock.restart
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
  TODAYSET=$ORIENT
  if [ "$ORIENT" = portrait ]; then
    TL=0; TR=$W; DPX=62; WPX=100; WDPX=46; CHPX=52; CDPX=40; CRH=80; CNPX=60; TODAY=72; HPX=40
    CELL=140; CX=$(( (W - 7 * CELL) / 2 ))         # calendar, centred, full width
    # Everything below the time hangs off the date line, which scales with the time
    # digits. Content taller than the screen (6-row months, the holiday line) shrinks
    # the digits until there is at least MARGIN above and below.
    MARGIN=64; TP=540; [ "$ROWS" -ge 6 ] && CRH=72
    while :; do
      TTOP=0; DTOP=$(( TP * 440 / 540 ))
      WTOP=$(( DTOP + 100 )); WDTOP=$(( DTOP + 215 )); ATOP=$(( DTOP + 272 ))
      R1=$(( DTOP + 360 )); CHEAD=$(( DTOP + 395 )); CDOW=$(( DTOP + 470 )); CROW=$(( DTOP + 525 ))
      HTOP=$(( CROW + ROWS * CRH + 22 ))
      bot=$(( CROW + ROWS * CRH - (CRH - CNPX) / 2 - 14 ))
      [ -f "$HOLFILE" ] && bot=$(( HTOP + HPX * 3 / 4 ))
      top=$(( TTOP + TP * 166 / 1000 ))
      over=$(( bot - top - (H - 2 * (TP * 166 / 1000)) ))
      [ "$over" -le 0 ] && break
      TP=$(( TP - (over * 1000 + 980) / 981 ))
    done
    d=$(( (H - (bot - top)) / 2 - top ))
    for v in TTOP DTOP WTOP WDTOP ATOP R1 CHEAD CDOW CROW HTOP; do eval "$v=\$(( $v + d ))"; done
  else
    # Left: time at the top, date, then the month (no header). Right: cards for
    # weather, air quality and the next holiday, separated by thin lines.
    LW=897; MG=56                                   # left column width, outer margin
    TL=0; TR=$LW; TP=526; TTOP=0; DTOP=422; DPX=58  # time digits start 84 px down
    CELL=109; CX=66; CHPX=0; CDOW=519; CDPX=45; CROW=593
    case $ROWS in 4) CRH=105; CNPX=65; TODAY=81;; 5) CRH=84; CNPX=52; TODAY=65;; *) CRH=70; CNPX=43; TODAY=53;; esac
    TODAYSET=landscape$ROWS
    KX=947; KW=445; KH=320                          # cards: left edge, width, height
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
fetch() { # fetch URL [timeout]
  if command -v curl >/dev/null 2>&1; then curl -s -m "${2:-25}" "$1"
  else wget -q -T "${2:-25}" -O - "$1"; fi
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
# ---- Updates over Wi-Fi --------------------------------------------------------------
# Every SYNC_EVERY seconds, ask SYNC_HOST (tools/sync-server.py on a computer) for its
# version: sha256 of the bundle followed by SYNC_KEY. A new version is downloaded,
# checked against that hash (so only the holder of the key can send updates),
# syntax-checked, copied over the extension and the clock restarts. The clock log is
# sent back on each check. Nothing on the Kindle listens for connections.
keyed() { { cat "$1"; printf '%s' "$SYNC_KEY"; } | sha256sum | cut -c1-64; }
post_log() {
  f=/tmp/tableclock.logpost
  { tail -n 260 "$SRC/clock.log"; echo "== watchdog.log"; tail -n 40 "$SRC/watchdog.log"; } > "$f" 2>/dev/null
  sz=$(wc -c < "$f"); [ "$sz" = "$lastpost" ] && return; lastpost=$sz
  u="/log?k=$(keyed "$f")"
  if command -v curl >/dev/null 2>&1; then curl -s -m 10 --data-binary @"$f" "http://$SYNC_HOST$u" >/dev/null
  elif wget --help 2>&1 | grep -q post-file; then wget -q -T 10 -O /dev/null --post-file="$f" "http://$SYNC_HOST$u"
  elif command -v nc >/dev/null 2>&1; then
    { printf 'POST %s HTTP/1.0\r\nHost: %s\r\nContent-Length: %s\r\n\r\n' "$u" "${SYNC_HOST%:*}" "$sz"
      cat "$f"; } | nc "${SYNC_HOST%:*}" "${SYNC_HOST##*:}" >/dev/null 2>&1
  fi
}
sync_once() {
  v=$(fetch "http://$SYNC_HOST/v" 8 2>/dev/null | tr -cd 0-9a-f | cut -c1-64)
  [ ${#v} -eq 64 ] || return 1
  post_log
  [ "$v" = "$(cat "$SRC/sync_version" 2>/dev/null)" ] && return 0
  log "sync: new version $(echo "$v" | cut -c1-8)"
  t=/tmp/tableclock.update; rm -rf "$t"; mkdir -p "$t/x"
  fetch "http://$SYNC_HOST/bundle.tar.gz" 60 > "$t/b.tgz" 2>/dev/null
  if [ "$(keyed "$t/b.tgz")" != "$v" ]; then log "sync: bundle failed its check, ignored"
  elif ! gzip -dc "$t/b.tgz" | (cd "$t/x" && tar -xf -); then log "sync: could not unpack"
  elif ! sh -n "$t/x/bin/clock.sh"; then log "sync: new clock.sh has errors, not applied"
  else
    cp -r "$t/x/." "$SRC/" && echo "$v" > "$SRC/sync_version" && log "sync: applied" && touch "$RESTART"
  fi
  rm -rf "$t"
}
sync_loop() {
  for c in sha256sum gzip tar; do
    command -v $c >/dev/null 2>&1 || { log "sync: $c missing, updates off"
      while [ ! -f "$STOP" ]; do sleep 3600; done; return; }
  done
  log "sync: checking $SYNC_HOST every ${SYNC_EVERY}s"
  lastpost=""
  while [ ! -f "$STOP" ]; do sync_once; sleep "$SYNC_EVERY"; done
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
next_holiday() { # sets HNAME, HDAY ("Fri 25 Dec"), HIN (days away; empty if the list ran out)
  k=$(printf '%04d-%02d-%02d' "$Y" "$M" "$D")
  line=$(grep '^[0-9]' "$HOLFILE" | sort | awk -v k="$k" '$1 >= k { print; exit }')
  HNAME=""; HDAY=""; HIN=""
  [ -n "$line" ] || return 1
  hd=${line%% *}; HNAME=${line#* }
  hy=${hd%%-*}; hm=${hd#*-}; hm=$(num "${hm%-*}"); hdd=$(num "${hd##*-}")
  HIN=$(( $(jdn "$hy" "$hm" "$hdd") - $(jdn "$Y" "$M" "$D") ))
  HDAY="$(echo "Sun Mon Tue Wed Thu Fri Sat" | cut -d' ' -f$(( $(dow "$hy" "$hm" "$hdd") + 1 ))) $hdd $(echo "Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec" | cut -d' ' -f"$hm")"
}
draw_holiday() {
  if ! next_holiday; then t="Holiday list needs updating"
  else
    case $HIN in 0) t="Today  ·  $HNAME";; 1) t="Tomorrow  ·  $HNAME";;
      *) t="$HNAME  ·  $HDAY  ·  in $HIN days";; esac
  fi
  txt "$MED" "$HPX" "$HTOP" "$CX" $(( W - CX - CELL * 7 )) c "$t"
}

draw_calendar() {
  Y=$(date +%Y); M=$(num "$(date +%m)"); D=$(num "$(date +%d)")
  cw=$(( CELL * 7 ))
  [ "$CHPX" -gt 0 ] && txt "$SEMI" "$CHPX" "$CHEAD" "$CX" $(( W - CX - cw )) c "$(date +'%B %Y' | tr a-z A-Z)"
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
      img "$DIR/fonts/today/$TODAYSET-$d.png" $(( x + (CELL - s) / 2 )) $(( y + (CRH - s) / 2 ))
    else
      txt "$REG" "$px" "$ty" "$x" $(( W - x - CELL )) c "$d"
      [ -f "$HOLFILE" ] && is_holiday "$Y" "$M" "$d" &&
        box $(( y + CRH / 2 + CNPX / 2 + 8 )) $(( x + CELL / 2 - 4 )) 8 8 BLACK
    fi
    d=$((d + 1)); slot=$((slot + 1))
  done
  [ -f "$HOLFILE" ] && [ "$ORIENT" = portrait ] && draw_holiday
}

# ---- Text widths (the Kindle can't measure text, so: advance widths per 1000 px) ----
MED_W="159 208 338 509 464 523 532 192 237 237 390 434 219 365 230 318 521 282 429 429 476 433 446 414 434 446 215 213 434 434 434 401 585 558 494 543 588 468 449 613 564 211 392 533 437 668 568 631 479 651 498 442 492 548 553 780 554 534 467 271 318 271 358 382 233 460 460 387 460 424 320 456 437 185 192 405 183 683 437 448 460 460 337 342 301 411 405 599 404 411 358 259 223 258 434"
REG_W="165 207 318 508 468 525 523 188 241 241 389 431 219 365 231 310 520 275 429 427 474 430 448 417 436 448 215 213 430 431 430 401 595 553 495 546 587 469 449 614 561 205 394 529 438 666 564 630 480 649 500 441 496 542 546 779 549 528 463 269 310 268 360 401 223 463 462 388 463 425 317 459 434 179 183 395 175 678 434 450 462 463 333 339 292 410 406 596 400 408 355 257 221 257 430"
textw() { # textw MED|REG PX TEXT -> width in px (no kerning; close enough to place things)
  if [ "$1" = MED ]; then _t=$MED_W; _dg=312; _md=116; else _t=$REG_W; _dg=314; _md=103; fi
  awk -v px="$2" -v s="$3" -v t="$_t" -v dg="$_dg" -v md="$_md" 'BEGIN {
    n = split(t, w, " "); a = " !\"#$%&\047()*+,-./0123456789:;<=>?@ABCDEFGHIJKLMNOPQRSTUVWXYZ[\\]^_`abcdefghijklmnopqrstuvwxyz{|}~"
    for (i = 1; i <= length(s); i++) { c = substr(s, i, 1)
      if (c == "°" || c == "\260") v += dg; else if (c == "·" || c == "\267") v += md
      else if ((j = index(a, c)) > 0) v += w[j] }
    printf "%d", v * px / 1000 + 0.5 }'
}
fitpx() { # fitpx MED|REG PX MAXW TEXT -> PX, or smaller so the text fits in MAXW
  _w=$(textw "$1" 1000 "$4"); [ "$_w" -gt 0 ] || { echo "$2"; return; }
  _p=$(( $3 * 1000 / _w )); [ "$_p" -lt "$2" ] && echo "$_p" || echo "$2"
}

# ---- Landscape cards: weather (with today's range), air quality, next holiday ------
card_lines() { # card_lines Y0 BIGFONT BIGPX BIGTEXT LINE1 LINE2: three left-aligned lines, centred in the card
  _p=$(fitpx MED "$3" "$KW" "$4")
  _h=$(( _p * 61 / 100 + 39 + 24 + 40 ))           # glyph heights + gaps, as designed
  _y=$(( $1 + (KH - _h) / 2 ))
  txt "$2" "$_p" $(( _y - _p * 22 / 100 )) "$KX" 0 l "$4"
  _y=$(( _y + _p * 61 / 100 + 24 ))
  [ -n "$5" ] && txt "$MED" 54 $(( _y - 13 )) "$KX" 0 l "$5"
  [ -n "$6" ] && txt "$REG" 44 $(( _y + 39 + 16 - 11 )) "$KX" 0 l "$6"
}
draw_cards() {
  load_weather
  box "$MG" "$LW" 3 $(( H - 2 * MG )) BLACK                 # column divider
  box $(( MG + KH )) "$KX" "$KW" 3 BLACK
  [ -f "$HOLFILE" ] && box $(( MG + 2 * KH )) "$KX" "$KW" 3 BLACK
  # weather: temperature, condition and humidity, then a low-high bar with "now"
  if [ -n "$T" ]; then
    tt="${T}°"; tw=$(textw MED 150 "$tt")
    txt "$MED" 150 77 "$KX" 0 l "$tt"
    cx=$(( KX + tw + 30 )); cond=$(condition "$C")
    txt "$MED" "$(fitpx MED 50 $(( KX + KW - cx )) "$cond")" 119 "$cx" 0 l "$cond"
    txt "$REG" 38 173 "$cx" 0 l "Humidity ${HU}%"
    by=267; bx0=$(( KX + 70 )); bx1=$(( KX + KW - 70 ))
    txt "$MED" 42 238 "$KX" 0 l "${LO}°"
    txt "$MED" 42 238 $(( KX + KW - $(textw MED 42 "${HI}°") )) 0 l "${HI}°"
    box $(( by - 6 )) "$bx0" $(( bx1 - bx0 )) 12 BLACK
    t=$T; [ "$t" -lt "$LO" ] && t=$LO; [ "$t" -gt "$HI" ] && t=$HI
    r0=$(( bx0 + 22 )); r1=$(( bx1 - 22 ))           # keep the ring inside the bar, clear of the labels
    if [ "$HI" -gt "$LO" ]; then px=$(( r0 + (r1 - r0) * (t - LO) / (HI - LO) )); else px=$(( (r0 + r1) / 2 )); fi
    img "$DIR/fonts/ring.png" $(( px - 22 )) $(( by - 22 ))
    txt "$REG" 32 294 $(( px - 60 )) $(( W - px - 60 )) c "now"
  else
    card_lines "$MG" "$MED" 130 "--°" "Weather needs Wi-Fi" ""
  fi
  # air quality
  if [ -n "$AQI" ]; then
    card_lines $(( MG + KH )) "$MED" 130 "AQI $AQI" "$AQICAT" "${PM25:+PM2.5 $PM25}"
  fi
  # next holiday
  if [ -f "$HOLFILE" ]; then
    Y=$(date +%Y); M=$(num "$(date +%m)"); D=$(num "$(date +%d)")
    if next_holiday; then
      case $HIN in 0) w="Today";; 1) w="Tomorrow";; *) w="in $HIN days";; esac
      card_lines $(( MG + 2 * KH )) "$MED" 96 "$HNAME" "$HDAY" "$w"
    else
      card_lines $(( MG + 2 * KH )) "$MED" 96 "Holidays" "List needs updating" ""
    fi
  fi
}

# ---- Full screen ------------------------------------------------------------------
draw_all() {
  layout
  box 0 0 "$W" "$H" WHITE
  draw_time
  if [ "$ORIENT" = portrait ]; then draw_weather; else draw_cards; fi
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
  [ -n "$POWERDEV" ] && return            # the power button exits instead
  now=$(date +%s); [ $((now - START)) -ge 10 ] || return
  keep=""
  for t in $seen; do [ $((now - t)) -lt 5 ] && keep="$keep $t"; done
  case " $keep " in *" $now "*) ;; *) keep="$keep $now";; esac
  seen=$keep
  [ $(echo $seen | wc -w) -ge 3 ] && { log "exit gesture"; touch "$STOP"; }
}
power_loop() { # a press of the power button (KEY_POWER, released) exits the clock
  exec 3< "$1"
  while [ ! -f "$STOP" ]; do
    ev=$(readev) || continue
    [ -n "$ev" ] || { sleep 1; continue; }
    set -- $ev
    if [ "$1:$2:$3" = 1:116:0 ] && [ $(( $(date +%s) - START )) -ge 5 ]; then
      log "power button: exit"; touch "$STOP"
    fi
  done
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
  touch /tmp/tableclock.exited   # tells the watchdog this was on purpose
  for p in $PIDS; do kill "$p" 2>/dev/null; done
  rm -f "$STOP" "$ROTFLAG"
  echo 3 > /sys/class/graphics/fb0/rotate 2>/dev/null
  lipc-set-prop com.lab126.powerd preventScreenSaver 0
  start lab126_gui 2>/dev/null || /etc/init.d/framework start 2>/dev/null
  exit 0
}

log "start"
echo $$ > /tmp/tableclock.pid
date +%s > /tmp/tableclock.alive.$$ && mv /tmp/tableclock.alive.$$ /tmp/tableclock.alive   # heartbeat for bin/watchdog.sh
rm -f "$STOP" "$ROTFLAG" "$RESTART"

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

# Keep the Library shortcut ("Table Clock") in documents/ in step with this version.
if ! cmp -s "$SRC/Table Clock.sh" "/mnt/us/documents/Table Clock.sh"; then
  cp "$SRC/Table Clock.sh" /mnt/us/documents/ 2>/dev/null && log "library shortcut installed"
fi

# A one-off maintenance script sent with an update (device/once.sh on the computer)
# runs once; its output goes to the log.
if [ -f "$SRC/once.sh" ] && command -v sha256sum >/dev/null 2>&1; then
  h=$(sha256sum "$SRC/once.sh" | cut -c1-64)
  if [ "$h" != "$(cat "$SRC/once.done" 2>/dev/null)" ]; then
    echo "$h" > "$SRC/once.done"; log "running once.sh"
    sh "$SRC/once.sh" 2>&1; log "once.sh finished ($?)"
  fi
fi

TOUCHDEV=""; POWERDEV=""
for h in /sys/class/input/event*; do
  case "$(cat "$h/device/name" 2>/dev/null)" in
    *[Tt]ouch*|*zforce*|*cyttsp*|*pt_mt*|*elan*|*[Cc]ypress*) TOUCHDEV=/dev/input/$(basename "$h");;
    *onkey*|*pwrkey*|*[Pp]ower*) POWERDEV=/dev/input/$(basename "$h");;
  esac
done
if echo x | od -An -tu2 >/dev/null 2>&1; then OD=1; else OD=0; fi
log "touch device: $TOUCHDEV, power button: ${POWERDEV:-none, three taps exit} (od=$OD)"
START=$(date +%s)
[ -n "$TOUCHDEV" ] && { touch_loop "$TOUCHDEV" & PIDS="$PIDS $!"; }
[ -n "$POWERDEV" ] && { power_loop "$POWERDEV" & PIDS="$PIDS $!"; }
weather_loop & PIDS="$PIDS $!"
[ -n "$SYNC_HOST" ] && [ -n "$SYNC_KEY" ] && { sync_loop & PIDS="$PIDS $!"; }
echo $PIDS > /tmp/tableclock.pids

apply_orientation
sleep 2   # give the first weather fetch a moment
draw_all; refresh flash
lastmin=$(date +%H%M); lastday=$(date +%d); n=0
while [ ! -f "$STOP" ]; do
  if [ -f "$RESTART" ]; then   # an update arrived: start the new version, keep the UI stopped
    rm -f "$RESTART"; log "restarting with the update"
    for p in $PIDS; do kill "$p" 2>/dev/null; done
    sh "$SRC/bin/start.sh"; exit 0
  fi
  if [ -f "$ROTFLAG" ]; then
    rm -f "$ROTFLAG"
    ROT=$(( (ROT + 1) % 4 ))
    apply_orientation; draw_all; refresh flash
  fi
  now=$(date +%H%M)
  if [ "$now" != "$lastmin" ]; then
    lastmin=$now; n=$((n + 1))
    date +%s > /tmp/tableclock.alive.$$ && mv /tmp/tableclock.alive.$$ /tmp/tableclock.alive
    for p in $PIDS; do   # a helper (touch, power, weather, sync) died: let the watchdog restart us
      kill -0 "$p" 2>/dev/null || { log "helper $p died; exiting for the watchdog"
        for q in $PIDS; do kill "$q" 2>/dev/null; done; exit 1; }
    done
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
