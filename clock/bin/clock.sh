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
WEEK_START=sun                           # sun | mon: first column of the calendar
HOLIDAYS=off                             # a list in holidays/ (e.g. india), or off
MIDDLE_CARD=aqi                          # aqi | countdown: the middle card
MATCHES=off                              # football leagues, most important first ("uefa.champions eng.1"), or off
CRICKET=off                              # a cricket team's number at ESPNcricinfo (6 = India): its matches too, with MATCHES; or off
NEWS=off                                 # news sources, most important first ("toi bbc"; see news_source), or off
CHARGE_LIMIT=off                         # the most the battery is charged to, in percent (60 to 90), or off; see limit_charge
SYNC_HOST=""                             # computer to fetch updates from (ip:port), or empty; searched for if it moves
SYNC_KEY=""                              # shared secret that signs those updates
SYNC_EVERY=60                            # seconds between update checks
MATCHES_EVERY=21600                      # seconds between fixture list checks (every minute during a match)
NEWS_EVERY=1800                          # seconds between news checks
WEATHER_EVERY=900                        # seconds between weather checks
FLASH_EVERY=30                           # full flashing refresh every N minutes
SLIDE_EVERY=15                           # seconds each page of the news stays, when the news is open
VIEW_TIMEOUT=45                          # seconds a full-screen view stays (not the big clock: it stays until tapped)
ROT=2                                    # framebuffer rotation: landscape, Kindle turned a quarter turn (3 = upright)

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
RESTART=/tmp/tableclock.restart
WAKE=/tmp/tableclock.wake                # a pipe: a tap ends the wait of the main loop
FB=/dev/fb0
PICS=$DIR/pics                           # pictures of pages that are ready to be shown (see open_page)
VIEWFLAG=/tmp/tableclock.view            # touch -> main loop: the view to show next
VIEWCUR=/tmp/tableclock.viewcur          # main loop -> touch: the view on screen now
CDFILE=${CDFILE:-$SRC/countdown}         # the day the countdown ends (YYYY-MM-DD), kept across restarts
CDMONTH=/tmp/tableclock.cdmonth          # what the countdown picker shows: "YYYY" (months) or "YYYY M" (days)
WEATHER=$DIR/weather
DRAWN=$DIR/drawn
# Matches: "epoch|home|away|time confirmed (true|false)|state (pre|in|post)|home score|away score|minute or HT|feed day|
# home's latest scorer|away's|home possession %|league|home team id|away team id|match id"
# (league = its place in MATCHES and its name, 1:eng.1)
MATCHFILE=$DIR/matches
# Cricket: the same, but 6, 7: scores as text ("187/3 (31.4/50 ov, target 244)"), 8 what is going on ("Lunch"), 10 summary,
# 11 "1st ODI", 12 ODI|T20|Test, 13 always 0:cricket, 14, 15 team ids with a c before them, 17 series id, 18 its name, 19 when it ended
CRICKFILE=$DIR/cricket
CRICK_OK=$DIR/cricket_ok
MATCHES_OK=$DIR/matches_ok                 # when they were last fetched
MDRAWN=$DIR/matches_drawn
TABLES=$DIR/table                          # + -LEAGUE: standings, "place|team id|name|played|goal difference|points|what the place means"
RESULTS=21600                              # results stay until 6 h after kick-off: about 4 h after the end
SHOWN=/tmp/tableclock.matches              # the ids of the matches on the screen, the same way
MPAGE=$DIR/match                           # + -ID: what the page of a match shows (see parse_match)
NEWSFILE=$DIR/news                         # the stories, best first: "epoch|source|headline|summary"; + -SOURCE: those of one source
NEWSSHOWN=/tmp/tableclock.news             # the story on the screen, the same way
WEATHER_OK=$DIR/weather_ok               # time (epoch) of the last weather fetch that worked
READING=/tmp/tableclock.reading          # the stories as they were when one was opened
READAT=/tmp/tableclock.readat            # "STORY PAGE" to show of them; no file = the one on the main screen
NEWS_OK=$DIR/news_ok                       # when a news source last answered
CALMONTH=/tmp/tableclock.calmonth         # the month the calendar shows, if not this one
LISTED=/tmp/tableclock.listed             # the matches on the page with all matches, in that order
AHEAD=/tmp/tableclock.ahead               # the matches whose pages are fetched in advance
NEWPAGES=/tmp/tableclock.newpages         # fetch_ahead -> main loop: there is something new to make ready
LISTAT=/tmp/tableclock.listat             # when such a page was last compared with the scores
BEAT=/tmp/tableclock.beat                # + -NAME: when a background loop last went round (see watch_over)
HOSTFILE=$SRC/sync_host                  # "SYNC_HOST found": where find_host last found the computer
WIFIOFF=$SRC/wifi_off                    # exists while wifi_reconnect has Wi-Fi turned off
CHARGER=/sys/devices/system/wario_charger/wario_charger0      # the MAX77696's controls; mode 5 = charging, 4 = off, powered by the cable, 0 = off, powered by the battery
LIMITED=$SRC/charge_limited              # exists while limit_charge has changed how the Kindle charges
UPTIME=${UPTIME:-/proc/uptime}
SWFILE=/tmp/tableclock.stopwatch           # "on START" (when it was at 0, in tenths of a second of uptime) or "off ELAPSED"; no file = 0
TMFILE=/tmp/tableclock.timer               # "on END MINUTES", "off LEFT MINUTES" (paused) or "set 0 MINUTES"
PIDS=""

log() { echo "$(date +%H:%M:%S) $*"; }

# ---- Drawing primitives (all draw without refreshing; refresh() shows them) --
W=1448; H=1072                           # the screen, in landscape
# txt FONT PX TOP LEFT RIGHT ALIGN(l|c) TEXT [white]
OVER=""                                    # -O: text without the white strip FBInk paints behind it
txt() {
  [ -n "$MAKING" ] && give_way
  _c=""; [ "$6" = c ] && _c=-m
  _w=$OVER; [ "$8" = white ] && _w="-h -O"      # not -C WHITE: that comes out black
  _s=$7; case "$_s" in -*) _s="−${_s#-}";; esac   # a leading "-" (-5°) would be read as an option
  "$FBINK" -q -b $_c $_w -t regular="$1",px=$2,top=$3,left=$4,right=$5 "$_s"
}
# box TOP LEFT WIDTH HEIGHT COLOR(BLACK|WHITE)
box() { [ -n "$MAKING" ] && give_way; "$FBINK" -q -b -B "$5" -k top=$1,left=$2,width=$3,height=$4; }
img() { [ -n "$MAKING" ] && give_way; "$FBINK" -q -b -g file="$1",x=$2,y=$3; }
panel() { img "$DIR/fonts/frames/$3x$4.png" "$2" "$1"; }   # panel TOP LEFT WIDTH HEIGHT: the rounded frame of a section, white inside
refresh() { # refresh [flash|fast|soft] [top left width height]; fast: pure black and white, leaves faint traces; soft: as when a page of a book is turned, clears most traces without a flash
  SETTLE=1; _f=""; case $1 in flash) _f=-f; CLEANAT=""; shift;; fast) _f="-W DU"; shift;; soft) _f="-f -W REAGL"; shift;; esac
  if [ $# -eq 4 ]; then "$FBINK" -q $_f -s top=$1,left=$2,width=$3,height=$4
  else "$FBINK" -q $_f -s; fi
  if [ $? = 0 ]; then DRAWBAD=0; else DRAWBAD=$(( ${DRAWBAD:-0} + 1 )); fi      # see watch_over
}

show_page() { # after a tap: at once in pure black and white (0.3 s instead of 0.5), then the greys, without a flash
  refresh fast; refresh soft; clean_soon
}
clean_soon() { timer_state; CLEANAT=$(( NOWT + 600 )); }
clean_page() { # a minute after the last tap, when nobody is using it: one flash, which clears the last traces. Not on a page that is being read
  [ -n "$CLEANAT" ] && [ "$NOWT" -ge "$CLEANAT" ] && [ ! -f "$VIEWFLAG" ] && case $VIEW in main|time) refresh flash;; esac
}

num() { _n=$1; while [ "${_n#0}" != "$_n" ] && [ ${#_n} -gt 1 ]; do _n=${_n#0}; done; echo "$_n"; }

HOLFILE=$DIR/holidays/$HOLIDAYS.txt

# ---- Layout -------------------------------------------------------------------
layout() {
  # Every section has a rounded frame. Left: the time, then the calendar or the matches (and this
  # week above them, without news). Right: weather, countdown or air quality, next holiday.
  # Across the bottom: the news.
  LW=914; MG=24                                   # left column width with its gap, margin of what is in the frames
  TTOP=28; DIGW=193; COLW=91                      # the time: its digits are images (fonts/time), this wide
  DTOP=392; DPX=66; DIC=49; BIC=76                # the date: top, text px, its symbol, the battery
  BDX=604; BDY=390                                # the timer beside it
  XL=6; FLW=902; FR=918; FRW=524; FW=1436         # frames: left and width of the two columns, width across both
  NY=892; NH=174                                  # the news
  BOT=1066; [ "$NEWS" != off ] && BOT=882         # where the columns end
  CELL=120; CX=37; CP=480; CPH=$(( BOT - CP )); CSET=landscape
  # Calendar rows this month (4-6) decide the size of the dates. Not needed with matches, and slow for a tap.
  [ "$MATCHES" != off ] || { _y=$(date +%Y); _m=$(num "$(date +%m)"); ROWS=$(( ($(slot1 "$_y" "$_m") + $(mdays "$_y" "$_m") + 6) / 7 )); }
  if [ "$MATCHES" != off ]; then                  # two matches; above them only this week, at the 4-row size
    LOGOS=$DIR/fonts/logos; LIVEW=108; CREST=92     # logos and crests are optional
    ROWS=4; CNPX=84; TODAY=104; CRH=104; CDPX=54; CDOW=486; CROW=556; CPH=212
    if [ "$NEWS" != off ]; then MP=480; MPH=402; else MP=700; MPH=366; fi
  elif [ "$NEWS" != off ]; then CDPX=46; CDOW=486; CROW=540; CSET=small
    case $ROWS in 4) CRH=82; CNPX=58; TODAY=72;; 5) CRH=66; CNPX=46; TODAY=58;; *) CRH=55; CNPX=38; TODAY=48;; esac
  else CDPX=54; CDOW=486; CROW=560
    case $ROWS in 4) CRH=120; CNPX=84; TODAY=104;; 5) CRH=98; CNPX=70; TODAY=86;; *) CRH=82; CNPX=58; TODAY=72;; esac
  fi
  # Cards: equally high, whether three, two or one; what is in them is KW wide at most and centred.
  # WH, C2H, C3H: heights of the frames, 0 = no such card; C2, C3: their tops (the first is at 6).
  KX=935; KW=489
  n=3; [ "$MIDDLE_CARD" != countdown ] && [ "$AQI_SCALE" = off ] && n=$(( n - 1 )); C2H=$(( n - 2 )); [ -f "$HOLFILE" ] || n=$(( n - 1 ))
  WH=$(( (BOT - 6 - (n - 1) * 10) / n )); C2=$(( 6 + WH + 10 )); C3=$C2; C3H=0
  if [ $C2H -gt 0 ]; then C2H=$(( n == 3 ? BOT - 6 - 20 - 2 * WH : WH )); C3=$(( C2 + C2H + 10 )); fi      # the middle one takes the odd pixel
  [ -f "$HOLFILE" ] && C3H=$WH
}

# ---- Time + date (AM/PM lives in the date line so the digits stay centred) -------
draw_time() {
  if [ "$H24" = 1 ]; then hh=$(date +%H); ap=""; else hh=$(num "$(date +%I)"); ap="  ·  $(date +%p)"; fi
  mm=$(date +%M)
  T="$hh:$mm"
  box 12 "$MG" $(( LW - 2 * MG )) 452 WHITE         # inside the frame, clear of its round corners
  x=$(( (LW - (${#T} - 1) * DIGW - COLW) / 2 ))
  while [ -n "$T" ]; do
    c=${T%"${T#?}"}; T=${T#?}
    if [ "$c" = : ]; then img "$DIR/fonts/time/colon.png" "$x" "$TTOP"; x=$(( x + COLW ))
    else img "$DIR/fonts/time/$c.png" "$x" "$TTOP"; x=$(( x + DIGW )); fi
  done
  # calendar symbol, the date and the battery, centred together
  dl="$(date '+%A, ')$(num "$(date +%d)")$(date '+ %B')$ap"; dw=$LW; bw=0; set -- $(battery); bt=""
  timer_state; sw_state; BADGE=""; SWBADGE=""
  if [ "$TS$SS_" != setoff ]; then      # shorter, for the timer or the stopwatch beside it, which takes the place of the battery
    dl="$(date '+%a, ')$(num "$(date +%d)")$(date '+ %b')"; dw=$(( BDX + 10 )); if badges; then dw=$(( BDX - 180 )); else dl=$dl$ap; fi
  else case $1 in ''|*[!0-9]*) ;; *)
    bt=$1%; bw=$(( 44 + BIC + 12 + $(textw SEMI "$DPX" "$bt") )); dl="$(date '+%a, ')$(num "$(date +%d)")$(date '+ %B')$ap"
    bi=$(( ($1 + 2) / 5 * 5 )); charged "$2" && bi=${bi}c;; esac
  fi
  p=$(fitpx SEMI "$DPX" $(( dw - 2 * MG - DIC - 18 - bw )) "$dl"); dt=$(textw SEMI "$p" "$dl"); [ -n "$bt" ] && bw=$(( 44 + BIC + 12 + $(textw SEMI "$p" "$bt") ))
  x=$(( (dw - DIC - 18 - dt - bw) / 2 ))
  img "$DIR/fonts/calendar.png" "$x" $(( DTOP + 9 ))
  txt "$SEMI" "$p" $(( DTOP + (DPX - p) * 794 / 1000 )) $(( x + DIC + 18 )) 0 l "$dl"
  if [ -n "$bt" ]; then
    x=$(( x + DIC + 18 + dt + 44 )); img "$DIR/fonts/battery/$bi.png" "$x" $(( DTOP + 13 ))
    txt "$SEMI" "$p" $(( DTOP + (DPX - p) * 794 / 1000 )) $(( x + BIC + 12 )) 0 l "$bt"
  fi
  [ "$TS" != set ] && draw_badge; [ "$SS_" = on ] && draw_swbadge
  return 0
}
badges() { [ "$TS" != set ] && [ "$SS_" = on ]; }      # both the timer and the stopwatch? Then they share the place. After timer_state and sw_state
draw_badge() { # the timer, while it is on or paused, right of the date
  timer_left; if [ "$TS" = on ]; then BADGE="Timer $CT"; else BADGE="Paused $CT"; fi
  if badges; then [ "$TS" = on ] && badge 658 236 timer "$CT" || badge 658 236 pause "$CT"; else badge "$BDX" 290 "" "$BADGE"; fi
}
sw_time() { # sets CT, after sw_state: what the home screen shows; from an hour on only the minutes
  count $(( SV / 10 )); [ "$SV" -ge 36000 ] && CT="$(( SV / 36000 )) h $(( SV / 600 % 60 )) m"; return 0
}
draw_swbadge() { # the stopwatch, while it runs
  sw_time; SWBADGE=$CT; if badges; then badge 414 236 stopwatch "$CT"; else badge "$BDX" 290 stopwatch "$CT"; fi
}
badge() { # badge LEFT WIDTH SYMBOL TEXT: white on black, beside the date
  img "$DIR/fonts/buttons/$2x66.png" "$1" "$BDY"; _i=0; [ -n "$3" ] && _i=56
  _p=$(fitpx SEMI 64 $(( $2 - 32 - _i )) "$4"); _v=$(( $1 + ($2 - _i - $(textw SEMI "$_p" "$4")) / 2 ))
  [ -n "$3" ] && img "$DIR/fonts/badges/$3.png" "$_v" $(( BDY + 10 ))
  txt "$SEMI" "$_p" $(( BDY + 33 - _p * 516 / 1000 )) $(( _v + _i )) 0 l "$4" white
}
refresh_time() { refresh 12 "$MG" $(( LW - 2 * MG )) 452; }
# ---- Weather --------------------------------------------------------------------
fetch() { # fetch URL [timeout]
  if command -v curl >/dev/null 2>&1; then curl -s -m "${2:-25}" "$1"
  else wget -q -T "${2:-25}" -O - "$1"; fi
}
round() { awk -v v="$1" 'BEGIN{ if (v == "") exit; printf "%d", (v < 0) ? v - 0.5 : v + 0.5 }'; }
dec() { awk -v v="$1" 'BEGIN{ if (v == "") exit; s = sprintf("%.1f", v); print (s == "-0.0") ? "0.0" : s }'; }   # one decimal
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
rlist() { # comma list -> space list of whole numbers ("-" where missing)
  echo "$1" | tr ',' '\n' | awk '$1 == "" || $1 == "null" { printf "- "; next } { printf "%d ", ($1 < 0) ? $1 - 0.5 : $1 + 0.5 }'
}
hours() { echo "$1" | tr ',' '\n' | cut -c12-13 | tr '\n' ' '; }   # ISO times -> hours
avg() { echo "$1" | tr ',' '\n' | awk '$1 != "" && $1 != "null" { s += $1; n++ } END { if (n) printf "%.1f", s / n }'; }

update_weather() {
  url="http://api.open-meteo.com/v1/forecast?latitude=$LAT&longitude=$LON&current=temperature_2m,weather_code,relative_humidity_2m,apparent_temperature,wind_speed_10m,is_day&hourly=temperature_2m,precipitation_probability,weather_code&forecast_hours=12&daily=temperature_2m_max,temperature_2m_min,weather_code,precipitation_probability_max,sunrise,sunset&forecast_days=4&timezone=auto"
  j=$(fetch "$url" 2>/dev/null)
  cur=${j#*\"current\":\{}; cur=${cur%%\}*}
  t=$(echo "$cur" | sed -n 's/.*"temperature_2m":\([-0-9.]*\).*/\1/p')
  [ -n "$t" ] || { log "weather fetch failed"; return 1; }
  dy=${j#*\"daily\":\{}; dy=${dy%%\}*}
  dmax=$(arr "$dy" temperature_2m_max); dmin=$(arr "$dy" temperature_2m_min)
  hr=${j#*\"hourly\":\{}; hr=${hr%%\}*}
  {
    kv T "$(round "$t")"; kv TD "$(dec "$t")"          # whole degrees for the bar, one decimal to show
    kv HID "$(dec "$(nth "$dmax" 1)")"; kv LOD "$(dec "$(nth "$dmin" 1)")"
    kv C "$(echo "$cur" | sed -n 's/.*"weather_code":\([0-9]*\).*/\1/p')"
    kv HU "$(round "$(echo "$cur" | sed -n 's/.*"relative_humidity_2m":\([0-9.]*\).*/\1/p')")"
    kv HI "$(round "$(nth "$dmax" 1)")"; kv LO "$(round "$(nth "$dmin" 1)")"
    kv ID "$(echo "$cur" | sed -n 's/.*"is_day":\([01]\).*/\1/p')"
    # for the full-screen weather view: feels like, wind, sun, next 12 hours, next 3 days
    kv FL "$(round "$(echo "$cur" | sed -n 's/.*"apparent_temperature":\([-0-9.]*\).*/\1/p')")"
    kv FLD "$(dec "$(echo "$cur" | sed -n 's/.*"apparent_temperature":\([-0-9.]*\).*/\1/p')")"
    kv WS "$(round "$(echo "$cur" | sed -n 's/.*"wind_speed_10m":\([0-9.]*\).*/\1/p')")"
    kv SR "$(nth "$(arr "$dy" sunrise)" 1 | cut -c12-16 | tr -d :)"
    kv SS "$(nth "$(arr "$dy" sunset)" 1 | cut -c12-16 | tr -d :)"
    kv HH "$(hours "$(arr "$hr" time)")"; kv HT "$(rlist "$(arr "$hr" temperature_2m)")"
    kv HP "$(rlist "$(arr "$hr" precipitation_probability)")"
    kv HC "$(rlist "$(arr "$hr" weather_code)")"
    kv DD "$(arr "$dy" time | tr ',' ' ')"; kv DHI "$(rlist "$dmax")"; kv DLO "$(rlist "$dmin")"
    kv DC "$(rlist "$(arr "$dy" weather_code)")"; kv DP "$(rlist "$(arr "$dy" precipitation_probability_max)")"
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
      [ -n "$v" ] && { kv AQI "$v"; kv AQICAT "$c"; [ -n "$p25" ] && kv PM25 "$(round "$p25")"
        [ -n "$p10" ] && kv PM10 "$(round "$p10")"
        [ "$AQI_SCALE" = india ] && { kv SI25 "$(india_aqi "$p25" 0)"; kv SI10 "$(india_aqi 0 "$p10")"; }
        kv AH "$(hours "$(arr "$aqh" time)")"; kv AP "$(rlist "$(arr "$aqh" pm2_5)")"; }
      :   # no air quality is not a failure: keep the weather
    fi
  } > "$WEATHER.tmp" || return 1
  # Only replace the file (which triggers a redraw) when a value actually changed.
  if [ -f "$WEATHER" ] && [ "$(cat "$WEATHER.tmp")" = "$(cat "$WEATHER")" ]; then
    rm -f "$WEATHER.tmp"; log "weather unchanged"
  else
    mv "$WEATHER.tmp" "$WEATHER" || return 1
    log "weather ${t}C aqi=${v:-?} (changed)"
  fi
  date +%s > "$WEATHER_OK.tmp" && mv "$WEATHER_OK.tmp" "$WEATHER_OK"
}
# ---- Football matches (ESPN's public feed, over plain HTTP) ----------------------------
# The league's scoreboard lists its match days; fetch those from today on until there
# are enough upcoming matches.
UTC_EPOCH='function ep(s,  y, m, d, a) {   # "2027-01-01T20:00Z" -> seconds since 1970
  y = substr(s, 1, 4); m = substr(s, 6, 2); d = substr(s, 9, 2)
  a = int((14 - m) / 12); y = y + 4800 - a; m = m + 12 * a - 3
  d = d + int((153 * m + 2) / 5) + 365 * y + int(y / 4) - int(y / 100) + int(y / 400) - 32045 - 2440588
  return d * 86400 + substr(s, 12, 2) * 3600 + substr(s, 15, 2) * 60 }'
# Cups list their stages instead of days: then ask for whole months, this one (as of
# yesterday, for a match that runs past midnight) and the next.
match_months() {
  awk -v now="$(date +%s)" 'BEGIN { n = int((now - 93600) / 86400) + 2440588
    a = n + 32044; b = int((4 * a + 3) / 146097); c = a - int(146097 * b / 4); d = int((4 * c + 3) / 1461)
    e = c - int(1461 * d / 4); m = int((5 * e + 2) / 153)
    y = 100 * b + d - 4800 + int(m / 10); m = m + 3 - 12 * int(m / 10)
    printf "%d%02d\n", y, m; if (++m > 12) { m = 1; y++ }; printf "%d%02d\n", y, m }'
}
match_days() { # scoreboard JSON on stdin -> the league's match days from today on, YYYYMMDD
  sed -n 's/.*"calendar":\[\([^]]*\)\].*/\1/p' | tr -d '"' | tr ',' '\n' |
    awk -v now="$(date +%s)" "$UTC_EPOCH"' /^20/ { if (ep($0) + 93600 > now) print substr($0, 1, 4) substr($0, 6, 2) substr($0, 9, 2) }'
}
parse_matches() { # parse_matches DAY|MONTH LEAGUE, scoreboard JSON on stdin -> MATCHFILE lines; finished ones only for a while
  awk -v ask="$1" -v lg="$2" -v keep="$RESULTS" -v now="$(date +%s)" "$UTC_EPOCH"'
    function feedday(s,  y, m, d) {   # the feed goes by New York days: before 05:00 UTC is the day before
      y = substr(s, 1, 4) + 0; m = substr(s, 6, 2) + 0; d = substr(s, 9, 2) + 0
      if (substr(s, 12, 2) + 0 < 5 && --d < 1) {
        if (--m < 1) { m = 12; y-- }
        d = (m == 2) ? ((y % 4 == 0 && y % 100) || y % 400 == 0 ? 29 : 28) : 30 + (m + (m > 7)) % 2 }
      return sprintf("%d%02d%02d", y, m, d) }
    function after(s, k,  i) { i = index(s, k); if (!i) return ""; s = substr(s, i + length(k)); return s }
    function val(s, k) { s = after(s, k); return substr(s, 1, index(s, "\"") - 1) }
    function side(s, w) { return after(s, "\"homeAway\":\"" w "\"") }
    { n = split($0, e, /"uid":"s:[0-9]+~l:[0-9]+~e:/)
      for (i = 2; i <= n; i++) if (e[i] ~ /^[0-9]+~c:/) {      # one match
        h = val(side(e[i], "home"), "\"shortDisplayName\":\""); a = val(side(e[i], "away"), "\"shortDisplayName\":\"")
        d = val(e[i], "\"date\":\""); st = val(e[i], "\"state\":\"")
        gsub(/[|\\]/, "", h); gsub(/[|\\]/, "", a)
        if (h == "" || a == "" || d == "") continue
        # over: keep the result for a while (RESULTS); postponed ones are not "completed"
        if (st == "post" && (ep(d) + keep < now || !index(e[i], "\"completed\":true"))) continue
        hid = val(after(side(e[i], "home"), "\"team\":{"), "\"id\":\""); aid = val(after(side(e[i], "away"), "\"team\":{"), "\"id\":\"")
        gsub(/[^0-9]/, "", hid); gsub(/[^0-9]/, "", aid)
        hs = as = c = ps = ""; split("", sc); day = (length(ask) == 6) ? feedday(d) : ask
        if (st == "in" || st == "post") {
          hs = val(side(e[i], "home"), "\"score\":\""); as = val(side(e[i], "away"), "\"score\":\"")
          gsub(/[^0-9]/, "", hs); gsub(/[^0-9]/, "", as)
          c = val(e[i], "\"displayClock\":\""); gsub(/[^0-9+\047]/, "", c)
          if (index(e[i], "\"STATUS_HALFTIME\"")) c = "HT"
          ps = val(after(side(e[i], "home"), "\"name\":\"possessionPct\""), "\"displayValue\":\""); gsub(/[^0-9.]/, "", ps)
          # goals in order, each under the team it counts for (own goals too): the last one of each team stays
          m = split(after(e[i], "\"details\":["), g, /[{]"type":[{]/)
          for (q = 2; q <= m; q++) if (index(g[q], "\"scoringPlay\":true")) {
            w = val(g[q], "\"shortName\":\""); sub(/^[^ ]*[.] /, "", w); gsub(/[|\\]/, "", w)
            t = val(g[q], "\"displayValue\":\""); gsub(/[^0-9+]/, "", t)
            if (w != "") sc[val(after(g[q], "\"team\":{"), "\"id\":\"") == hid] = w (index(g[q], "\"ownGoal\":true") ? " og " : " ") t "\047"
          }
        }
        printf "%d|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s\n", ep(d), h, a, (index(e[i], "\"timeValid\":false") ? "false" : "true"), st, hs, as, c, day, sc[1], sc[0], ps, lg, hid, aid, substr(e[i], 1, index(e[i], "~") - 1) } }'
}
save_matches() { # MATCHFILE.tmp -> MATCHFILE, if it differs
  sort -t'|' -k1,1n -k13,13 "$MATCHFILE.tmp" > "$MATCHFILE.new" && rm -f "$MATCHFILE.tmp"
  if cmp -s "$MATCHFILE.new" "$MATCHFILE"; then rm -f "$MATCHFILE.new"; return 1; fi
  mv "$MATCHFILE.new" "$MATCHFILE"
}
scores() { fetch "http://site.api.espn.com/apis/site/v2/sports/soccer/$1/scoreboard$2" 2>/dev/null; }   # scores LEAGUE [?dates=]
fetch_league() { # fetch_league N:LEAGUE -> its upcoming matches in MATCHFILE.part
  : > "$MATCHFILE.part" || return 1
  j=$(scores "${1#*:}")
  case "$j" in *'"calendar":['*) ;; *) log "matches: fetch failed (${1#*:})"; return 1;; esac
  days=$(echo "$j" | match_days | head -n 5); [ -n "$days" ] || days=$(match_months)
  for d in $days; do
    j=$(scores "${1#*:}" "?dates=$d")
    case "$j" in *'"events":['*) ;; *) log "matches: fetch failed for $d (${1#*:})"; return 1;; esac
    echo "$j" | parse_matches "$d" "$1" >> "$MATCHFILE.part"
    [ "$(grep -vc '|post|' "$MATCHFILE.part")" -ge 12 ] && break
  done
  return 0
}
update_matches() {
  : > "$MATCHFILE.tmp" || return 1
  k=0; miss=0
  for l in $MATCHES; do
    k=$((k + 1))
    if fetch_league "$k:$l"; then cat "$MATCHFILE.part" >> "$MATCHFILE.tmp"
    else   # keep what we had of this league
      miss=$((miss + 1)); awk -F'|' -v l="$k:$l" '$13 == l || $13 == ""' "$MATCHFILE" 2>/dev/null >> "$MATCHFILE.tmp"
    fi
  done
  rm -f "$MATCHFILE.part"
  [ $miss = $k ] && { rm -f "$MATCHFILE.tmp"; return 1; }
  if save_matches; then log "matches: $(wc -l < "$MATCHFILE" | tr -d ' ') upcoming (changed)"
  else log "matches unchanged"; fi
  [ $miss = 0 ] && date +%s > "$MATCHES_OK"
}
live_days() { # "N:LEAGUE/DAY" in the feed, for matches that have started and aren't over
  awk -F'|' -v now="$(date +%s)" '$9 != "" && $5 != "post" && $1 <= now && now < $1 + 10800 && !s[$13 "/" $9]++ { print $13 "/" $9 }' "$MATCHFILE" 2>/dev/null
}
update_live() { # update_live N:LEAGUE/DAY...: fetch only those days again, for the scores
  for x; do
    l=${x%/*}; d=${x#*/}; j=$(scores "${l#*:}" "?dates=$d")
    case "$j" in *'"events":['*) ;; *) return 1;; esac
    { awk -F'|' -v d="$d" -v l="$l" '$9 != d || $13 != l' "$MATCHFILE"; echo "$j" | parse_matches "$d" "$l"; } > "$MATCHFILE.tmp" || return 1
    save_matches
  done
  date +%s > "$MATCHES_OK"
}
# The page of one match. parse_match HOME-ID, summary JSON on stdin -> lines:
#   H|state|home score|away score|minute or HT     V|stadium
#   S|label|home|away        statistics (before the match: goals this season)
#   F|home form|away form    last five results, the latest last: WDLWW
#   M|epoch|home id|score|score|away id            earlier meetings, the latest first
#   G|h or a|Player 12', 38'                       scorers and red cards of a team
parse_match() {
  awk -v hid="$1" "$UTC_EPOCH"'
    function after(s, k,  i) { i = index(s, k); if (!i) return ""; return substr(s, i + length(k)) }
    function upto(s, k,  i) { i = index(s, k); return i ? substr(s, 1, i - 1) : s }
    function val(s, k) { s = after(s, k); return substr(s, 1, index(s, "\"") - 1) }
    function side(s, w) { return after(s, "\"homeAway\":\"" w "\"") }
    function clean(s) { gsub(/[|\\]/, "", s); return s }
    function numb(s) { gsub(/[^0-9.]/, "", s); return s }
    function st(t, n) { return numb(val(after(B[t], "\"name\":\"" n "\""), "\"displayValue\":\"")) }
    function row(l, h, a, p) { if (h != "" && a != "") printf "S|%s|%s|%s\n", l, (p ? int(h + 0.5) "%" : h), (p ? 100 - int(h + 0.5) "%" : a) }
    function stat(l, n) { row(l, st("h", n), st("a", n)) }
    { all = all $0 }
    END {
      h = after(all, "\"header\":{\"id\":"); if (h == "" || !index(all, "\"boxscore\":{")) exit
      state = val(h, "\"state\":\""); c = val(h, "\"displayClock\":\""); gsub(/[^0-9+\047]/, "", c)
      if (index(upto(h, "\"news\":"), "\"STATUS_HALFTIME\"")) c = "HT"
      printf "H|%s|%s|%s|%s\n", state, numb(val(side(h, "home"), "\"score\":\"")), numb(val(side(h, "away"), "\"score\":\"")), c
      v = val(upto(after(all, "\"venue\":{"), "}"), "\"fullName\":\""); if (v != "") print "V|" clean(v)
      n = split(upto(after(all, "\"boxscore\":{"), "\"format\":"), e, /[{]"team":[{]"id":"/)
      for (i = 2; i <= n; i++) B[(substr(e[i], 1, index(e[i], "\"") - 1) == hid) ? "h" : "a"] = e[i]
      if (state == "pre") { stat("Scored", "totalGoals"); stat("Conceded", "goalsConceded") }
      else {
        if (st("h", "possessionPct") + st("a", "possessionPct") > 0) row("Possession", st("h", "possessionPct"), st("a", "possessionPct"), 1)
        stat("Shots", "totalShots"); stat("On target", "shotsOnTarget"); stat("Corners", "wonCorners")
      }
      n = split(upto(after(all, "\"lastFiveGames\":["), "\"leaders\":"), e, /"displayOrder":/); split("", f)
      for (i = 2; i <= n; i++) { w = (val(e[i], "\"team\":{\"id\":\"") == hid) ? "h" : "a"
        m = split(e[i], g, /"gameResult":"/); for (k = 2; k <= m; k++) f[w] = f[w] substr(g[k], 1, 1) }
      if (f["h"] f["a"] != "") printf "F|%s|%s\n", f["h"], f["a"]
      n = split(after(all, "\"seasonseries\":["), e, /"uid":"s:[0-9]+~l:[0-9]+~e:[0-9]+~c:/)
      for (i = 2; i <= n && i <= 6; i++) if (index(e[i], "\"completed\":true") && (d = val(e[i], "\"date\":\"")) != "") {
        x = side(e[i], "home"); y = side(e[i], "away")
        printf "M|%d|%s|%s|%s|%s\n", ep(d), numb(val(after(x, "\"team\":{"), "\"id\":\"")), numb(val(x, "\"score\":\"")), numb(val(y, "\"score\":\"")), numb(val(after(y, "\"team\":{"), "\"id\":\"")) }
      n = split(upto(after(all, "\"keyEvents\":["), "\"commentary\":"), e, /[{]"id":"[0-9]+","type":[{]/)
      for (i = 2; i <= n; i++) { t = val(e[i], "\"type\":\""); red = (t ~ /red-card/)
        if ((!red && !index(e[i], "\"scoringPlay\":true")) || index(e[i], "\"shootout\":true")) continue
        w = (val(e[i], "\"team\":{\"id\":\"") == hid) ? "h" : "a"
        p = clean(val(after(e[i], "\"participants\":["), "\"displayName\":\"")); if (p == "") continue
        c = val(after(e[i], "\"clock\":{"), "\"displayValue\":\""); gsub(/[^0-9+]/, "", c)
        if (match(p, /^[^ ]+ /)) p = substr(p, RLENGTH + 1)       # without the first name
        printf "E|%s|%d|%s|%s %s%s\n", w, c, red ? "card" : "ball", p, c "\047", (t ~ /penalty/) ? " pen" : (t ~ /own/) ? " og" : "" }
    }'
}
crick_line() { awk -F'|' -v e="$1" '$16 == e { print; exit }' "$CRICKFILE" 2>/dev/null; }      # crick_line MATCH-ID
update_match() { # update_match MATCH-ID [ahead]: fetch its page; the first line is the time of its last change
  _st=$(match_state "$1")
  l=$(crick_line "$1" | cut -d'|' -f5,17)
  if [ -n "$l" ]; then
    fetch "http://site.api.espn.com/apis/site/v2/sports/cricket/${l#*|}/summary?event=$1" 2>/dev/null | parse_cricket_page "${l%|*}" > "$MPAGE-$1.${2:-new}"
    keep_page "$1" "$2"; return
  fi
  l=$(awk -F'|' -v e="$1" '$16 == e { print substr($13, index($13, ":") + 1), $14; exit }' "$MATCHFILE" 2>/dev/null)
  [ -n "$l" ] || return 1
  fetch "http://site.api.espn.com/apis/site/v2/sports/soccer/${l% *}/summary?event=$1" 2>/dev/null | parse_match "${l#* }" > "$MPAGE-$1.${2:-new}"
  keep_page "$1" "$2"
}
keep_page() { # keep_page MATCH-ID [ahead]: take over what was fetched, if there is something new; -ID.at is when, and the state of the match (_st)
  if [ -s "$MPAGE-$1.${2:-new}" ]; then
    if [ "$(sed 1d "$MPAGE-$1" 2>/dev/null)" != "$(cat "$MPAGE-$1.${2:-new}")" ]; then { date +%s; cat "$MPAGE-$1.${2:-new}"; } > "$MPAGE-$1.${2:-new}2" && mv "$MPAGE-$1.${2:-new}2" "$MPAGE-$1"; fi
    echo "$(date +%s) $_st" > "$MPAGE-$1.at"
  fi
  rm -f "$MPAGE-$1.${2:-new}"
}
match_state() { # match_state MATCH-ID -> pre, in or post, and "on" while it is being played
  _x=$(awk -F'|' -v e="$1" '$16 == e { print $5; exit }' "$MATCHFILE" "$CRICKFILE" 2>/dev/null); match_on "$1" && _x=${_x}on; echo "$_x"
}
page_age() { # page_age MATCH-ID -> seconds since its page was fetched; nothing if there is none for the state the match is in
  { read -r _at _s < "$MPAGE-$1.at"; } 2>/dev/null && [ -f "$MPAGE-$1" ] && [ "$_s" = "$(match_state "$1")" ] && echo $(( $(date +%s) - _at ))
}
open_match() { # open_match MATCH-ID: before its page is shown; sets MID and MNEXT, when to fetch it (again)
  MID=$1; MNEXT=0; _a=$(page_age "$1"); _keep="|$1|$(cat "$SHOWN" "$AHEAD" 2>/dev/null)|"
  for x in "$MPAGE"-*; do x=${x%.*}; case $_keep in *"|${x#"$MPAGE"-}|"*) ;; *) rm -f "$x" "$x.at";; esac; done
  if [ -z "$_a" ] || { [ "$_a" -gt 90 ] && match_on "$1"; }; then rm -f "$MPAGE-$1" "$MPAGE-$1.at"            # an old score would be wrong
  elif match_on "$1"; then MNEXT=$(( $(date +%s) - _a + 60 )); elif [ "$_a" -lt 1800 ]; then MNEXT=$(( $(date +%s) - _a + 3600 )); fi
}
fetch_ahead() { # the pages of the matches on the home screen and on the page with all matches, so they open at once; during a match every minute
  SHWAS=$(cat "$SHOWN" 2>/dev/null); next_matches 8 | cut -d'|' -f10 | tr '\n' '|' > "$AHEAD.new"; mv "$AHEAD.new" "$AHEAD"; miss=0
  for x in $(echo "$SHWAS$(cat "$AHEAD")" | tr '|' ' '); do
    _a=$(page_age "$x"); _l=1700; match_on "$x" && _l=45
    [ -n "$_a" ] && [ "$_a" -lt $_l ] && continue
    update_match "$x" ahead      # its own files: the page may be opened meanwhile
    _a=$(page_age "$x"); if [ "${_a:-9999}" -lt $_l ]; then touch "$NEWPAGES"; else miss=$((miss + 1)); [ $miss = 2 ] && return; fi      # no internet? The scores come first
  done
}
match_on() { # match_on MATCH-ID: has it started, and isn't it over?
  [ -n "$(awk -F'|' -v e="$1" -v now="$(date +%s)" '$16 == e && $5 != "post" && $1 <= now && now < $1 + 10800' "$MATCHFILE" 2>/dev/null)$(crick_line "$1" | awk -F'|' -v now="$(date +%s)" "$CRICK_ON"' on(now)')" ]
}
parse_table() { # standings JSON on stdin -> lines for the TABLES file
  awk '
    function val(s, k,  i) { i = index(s, k); if (!i) return ""; s = substr(s, i + length(k)); return substr(s, 1, index(s, "\"") - 1) }
    function stat(s, n,  i) { i = index(s, "\"name\":\"" n "\""); return i ? val(substr(s, i), "\"displayValue\":\"") : "" }
    { n = split($0, e, /[{]"team":[{]"id":"/)
      for (i = 2; i <= n; i++) {
        id = substr(e[i], 1, index(e[i], "\"") - 1); t = val(e[i], "\"shortDisplayName\":\""); r = stat(e[i], "rank")
        z = (p = index(e[i], "\"note\":{")) ? val(substr(e[i], p), "\"description\":\"") : ""
        gsub(/[^0-9]/, "", id); gsub(/[^0-9]/, "", r); gsub(/[|\\]/, "", t); gsub(/[|\\]/, "", z)
        g = stat(e[i], "pointDifferential"); gsub(/[^0-9+-]/, "", g)
        if (id != "" && t != "" && r != "") printf "%d|%s|%s|%d|%s|%d|%s\n", r, id, t, stat(e[i], "gamesPlayed"), g, stat(e[i], "points"), z } }' | sort -t'|' -k1,1n
}
update_tables() { # the standings of each league in MATCHES
  for l in $MATCHES; do
    fetch "http://site.api.espn.com/apis/v2/sports/soccer/$l/standings" 2>/dev/null | parse_table > "$TABLES.tmp"
    # not for a group stage: several teams in first place
    if [ "$(grep -c '^1|' "$TABLES.tmp")" -eq 1 ] && [ "$(wc -l < "$TABLES.tmp")" -le 36 ]; then mv "$TABLES.tmp" "$TABLES-$l"; fi
  done
  rm -f "$TABLES.tmp"
}
crick_days() { # crick_days FROM TO: the days from today on, YYYYMMDD
  _d=$1; while [ "$_d" -le "$2" ]; do set -- "$1" "$2" $(local_time $(( $(date +%s) + _d * 86400 ))); printf '%d%02d%02d\n' "$3" "$4" "$5"; _d=$((_d + 1)); done
}
parse_cricket() { # parse_cricket DAY, the feed on stdin -> CRICKFILE lines
  awk -v day="$1" "$UTC_EPOCH"'
    function after(s, k,  i) { i = index(s, k); return i ? substr(s, i + length(k)) : "" }
    function val(s, k) { s = after(s, k); s = substr(s, 1, index(s, "\"") - 1); gsub(/&amp;/, "\\&", s); gsub(/[|\\]/, "", s); return s }
    { all = all $0 }
    END { n = split(all, e, /"id":"[0-9]+","competitionId":"/)
      for (i = 1; i <= n; i++) {
        if (i > 1) { split("", T); split("", I); split("", S); d = val(e[i], "\"date\":\""); st = val(e[i], "\"status\":\"")
          m = split(after(e[i], "\"competitors\":["), c, /~t:/)
          for (k = 2; k <= m; k++) if (c[k] ~ /^[0-9]+","type":"team"/) { w = val(c[k], "\"homeAway\":\""); if (w in I) continue
            I[w] = substr(c[k], 1, index(c[k], "\"") - 1); S[w] = val(c[k], "\"score\":\""); T[w] = val(c[k], "\"displayName\":\"") }
          f = after(e[i], "\"fullStatus\":{"); t = val(e[i], "\"title\":\""); sub(/ *[(].*/, "", t)
          if (d != "" && T["home"] != "" && T["away"] != "" && st ~ /^(pre|in|post)$/)
            printf "%d|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|0:cricket|c%s|c%s|%s|%s|%s|\n", ep(d), T["home"], T["away"], (index(e[i], "\"timeValid\":false") ? "false" : "true"), st, S["home"], S["away"], val(after(f, "\"type\":{"), "\"description\":\""), day, val(f, "\"summary\":\""), t, val(e[i], "\"eventType\":\""), I["home"], I["away"], substr(e[i], 1, index(e[i], "\"") - 1), lg, ln }
        x = e[i]; while (match(x, /"uid":"s:[0-9]+~l:[0-9]+","name":"/)) {      # the series of the matches that follow
          lg = substr(x, RSTART, RLENGTH); sub(/.*~l:/, "", lg); sub(/".*/, "", lg); x = substr(x, RSTART + RLENGTH); ln = substr(x, 1, index(x, "\"") - 1); gsub(/[|\\]/, "", ln); sub(/ [0-9\/]+$/, "", ln) } } }'
}
update_cricket() { # update_cricket [live]: the matches from yesterday to two weeks ahead, or only those that are on
  if [ "$1" = live ]; then days=$(awk -F'|' "$CRICK_ON"' on(now) { print $9 }' now="$(date +%s)" "$CRICKFILE" 2>/dev/null | sort -u); [ -n "$days" ] || return 0
  else days=$(crick_days -1 14); fi
  : > "$CRICKFILE.part" || return 1
  for d in $days; do
    j=$(fetch "http://site.web.api.espn.com/apis/v2/scoreboard/header?sport=cricket&team=$CRICKET&dates=$d" 2>/dev/null)
    case "$j" in *'"sports":['*) ;; *) log "cricket: fetch failed for $d"; rm -f "$CRICKFILE.part"; return 1;; esac
    echo "$j" | parse_cricket "$d" >> "$CRICKFILE.part"
    [ "$1" = live ] || [ "$(cut -d'|' -f5,16 "$CRICKFILE.part" | sort -u | grep -c '^pre')" -lt 4 ] || break
  done
  # Each match once. When it ended: now, if it was on before; for one that was over when first seen, about when it must have been.
  touch "$CRICKFILE"
  { cat "$CRICKFILE.part"; [ "$1" = live ] && cat "$CRICKFILE"; } | awk -F'|' -v OFS='|' -v now="$(date +%s)" -v old="$CRICKFILE" '
    BEGIN { while ((getline x < old) > 0) { split(x, o, "|"); was[o[16]] = o[5]; end[o[16]] = o[19] } }
    s[$16]++ { next }
    $5 == "post" { $19 = end[$16]; if ($19 == "") { $19 = now; if (!($16 in was)) { t = $1 + ($12 == "Test" ? 388800 : $12 == "ODI" ? 30600 : 14400); if (t < now) $19 = t } } }
    { print }' | sort -t'|' -k1,1n > "$CRICKFILE.new"
  rm -f "$CRICKFILE.part"; date +%s > "$CRICK_OK"
  if cmp -s "$CRICKFILE.new" "$CRICKFILE"; then rm -f "$CRICKFILE.new"; else mv "$CRICKFILE.new" "$CRICKFILE"; log "cricket: $(grep -vc '|post|' "$CRICKFILE") matches (changed)"; fi
}
# awk, on a CRICKFILE line: on(now) is it being played, or about to be (rain can hold up the start)?
CRICK_ON='function on(now) { return $1 <= now && ($5 == "in" ? now < $1 + ($12 == "Test" ? 475200 : 50400) : $5 == "pre" && now < $1 + 21600) }'
# A CRICKFILE line on stdin -> "large text|overs|line below|team id|score|the other team and its score|runs|overs bowled|overs in all|target"
crick_text() {
  awk -F'|' -v me="c$CRICKET" '
    function bare(s) { sub(/ *[(].*/, "", s); return s }
    function long(s) { sub(/ *[(].*/, "", s); gsub(/wkts/, "wickets", s); gsub(/wkt/, "wicket", s); gsub(/inns/, "innings", s); return s }
    { mine = ($14 == me) ? 2 : 3; b = 0                       # b: who bats, 2 home or 3 away
      if ($6 ~ / ov/) b = 2; if ($7 ~ / ov/ && (!b || $7 ~ /target/)) b = 3
      if (!b && ($6 == "") != ($7 == "")) b = ($6 != "") ? 2 : 3
      if (!b) b = mine
      o = 5 - b; sc = $(b + 4); ot = $(o + 4); big = $b " " bare(sc); id = $(b + 12); ov = all = tg = ""
      if (match(sc, /[0-9.]+(\/[0-9]+)? ov/)) { ov = substr(sc, RSTART, RLENGTH - 3); if (split(ov, q, "/") > 1) all = q[2]; ov = q[1] }
      if (match(sc, /target [0-9]+/)) tg = substr(sc, RSTART + 7, RLENGTH - 7)
      if (all == "") all = ($12 == "ODI") ? 50 : ($12 == "T20") ? 20 : ""
      r = bare(sc); sub(/.*& */, "", r); r = r + 0
      if ($5 == "post") { ov = ""; x = long($10)
        if (split(x, q, " won by ") == 2) { gsub(/^ +/, "", q[1]); w = (q[1] == $2) ? 2 : (q[1] == $3) ? 3 : (index($mine, q[1]) ? mine : 5 - mine); id = $(w + 12); big = $w " won"; l = "by " q[2] " v " $(5 - w) }
        else { big = $2 " v " $3; id = me; l = (x != "") ? x : $8 } }
      else if ($6 $7 == "") { big = $2 " v " $3; id = me; l = (x = long($10)) != "" ? x : "About to start" }
      else if (tg != "" && tg > r) l = (tg - r) " to beat " $o
      else if ($12 == "Test" && $10 ~ / (lead|trail) /) l = long($10)
      else { l = "against " $o; if ($8 ~ /^(Lunch|Tea|Dinner|Drinks|Innings|Stumps|Rain|Bad|Wet|Delayed)/) l = $8 "  ·  v " $o }
      print big "|" (ov == "" ? "" : ov " ov") "|" l "|" id "|" bare(sc) "|" (ot == "" ? "" : $o " " bare(ot)) "|" r "|" ov "|" all "|" tg }'
}
parse_cricket_page() { # parse_cricket_page PRE|IN|POST, the page of a match on stdin -> V|ground, B|batter|runs|balls|not out, W|bowler|wickets/runs|overs, N|batting|bowling team, X|fours|sixes|extras, M|epoch|team|score|score|team
  awk -v st="$1" "$UTC_EPOCH"'
    function after(s, k,  i) { i = index(s, k); return i ? substr(s, i + length(k)) : "" }
    function val(s, k) { s = after(s, k); s = substr(s, 1, index(s, "\"") - 1); gsub(/[|\\]/, "", s); return s }
    function name(s) { if (match(s, /^[^ ]+ /)) s = substr(s, RLENGTH + 1); return s }      # without the first name or the initials
    function bare(s) { sub(/ *[(].*/, "", s); return s }
    { all = all $0 }
    END {
      if (!index(all, "\"header\":{")) exit
      print "P"; v = val(after(all, "\"venue\":{"), "\"fullName\":\""); if (v != "") print "V|" v
      n = split(after(all, "\"matchcards\":["), e, /"playerDetails":\[/); bi = wi = 0
      for (i = 2; i <= n; i++) { h = e[i - 1]; while (k = index(h, "}]")) h = substr(h, k + 2)
        ty = val(h, "\"typeID\":\""); q = val(h, "\"inningsNumber\":\"") + 0; x = e[i]; if (k = index(x, "]")) x = substr(x, 1, k - 1)
        if (ty == "11" && q > bi) { bi = q; B = x; bt = val(h, "\"teamName\":\""); ex = val(h, "\"extras\":\"") }
        if (ty == "12" && q > wi) { wi = q; W = x; wt = val(h, "\"teamName\":\"") } }
      if (bi) { n = split(B, e, /"playerID":"/); split("", d)
        for (i = 2; i <= n; i++) { R[i] = val(e[i], "\"runs\":\""); f4 += val(e[i], "\"fours\":\""); f6 += val(e[i], "\"sixes\":\""); no[i] = (val(e[i], "\"dismissal\":\"") == "not out") }
        for (c = 0; c < 2; c++) { b = 0      # during the match first those who are batting, then the best
          for (i = 2; i <= n; i++) if (R[i] != "" && !d[i]) { v = R[i] + ((st == "in" && no[i]) ? 10000 : 0); if (!b || v > bv) { b = i; bv = v } }
          if (b) { d[b] = 1; printf "B|%s|%s|%s|%s\n", name(val(e[b], "\"playerName\":\"")), R[b], val(e[b], "\"ballsFaced\":\""), no[b] ? "*" : "" } }
        x = 0; while (match(ex, /[0-9]+/)) { x += substr(ex, RSTART, RLENGTH); ex = substr(ex, RSTART + RLENGTH) }
        printf "N|%s|%s\nX|%d|%d|%d\n", bt, wt, f4, f6, x }
      if (wi) { n = split(W, e, /"playerID":"/); split("", d)
        for (c = 0; c < 2; c++) { b = 0
          for (i = 2; i <= n; i++) if (!d[i] && val(e[i], "\"overs\":\"") != "") { v = val(e[i], "\"wickets\":\"") * 1000 - val(e[i], "\"conceded\":\""); if (!b || v > bv) { b = i; bv = v } }
          if (b) { d[b] = 1; o = val(e[b], "\"overs\":\""); sub(/\.0$/, "", o); printf "W|%s|%s/%s|%s\n", name(val(e[b], "\"playerName\":\"")), val(e[b], "\"wickets\":\""), val(e[b], "\"conceded\":\""), o } } }
      n = split(after(all, "\"headToHeadGames\":["), e, /"gameDate":"/); c = 0
      for (i = 2; i <= n && c < 5; i++) { d1 = substr(e[i], 1, index(e[i], "\"") - 1); if (dd[d1]++) continue
        a = bare(val(e[i], "\"homeTeamScore\":\"")); b = bare(val(e[i], "\"awayTeamScore\":\"")); if (a b == "") continue
        c++; printf "M|%d|c%s|%s|%s|c%s\n", ep(d1), val(e[i], "\"homeTeamId\":\""), a, b, val(e[i], "\"awayTeamId\":\"") }
    }'
}
matches_loop() {
  due=0; bad=0; tdue=0; live=0; cdue=0
  while [ ! -f "$STOP" ]; do
    beat matches; now=$(date +%s)
    if [ "$now" -ge "$due" ]; then
      if update_matches; then due=$((now + MATCHES_EVERY)); else due=$((now + 600)); fi
      update_tables; tdue=$((now + 600))
    else
      days=$(live_days)
      if [ -n "$days" ]; then
        if update_live $days; then bad=0
        else [ $bad = 0 ] && log "matches: live scores failed"; bad=1; fi
      fi
      # the tables: every 10 minutes during matches, and twice more after the last one
      if [ -n "$days" ]; then live=2; fi
      if [ $live -gt 0 ] && [ "$now" -ge "$tdue" ]; then
        update_tables; tdue=$((now + 600)); [ -n "$days" ] || live=$((live - 1))
      fi
    fi
    if [ "$CRICKET" != off ]; then
      if [ "$now" -ge "$cdue" ]; then
        if update_cricket; then cdue=$((now + MATCHES_EVERY)); else cdue=$((now + 600)); fi
      else update_cricket live; fi
    fi
    begun=$now; fetch_ahead
    while [ $(( $(date +%s) - begun )) -lt 56 ] && [ "$(date +%s)" -ge "$begun" ] && [ ! -f "$STOP" ]; do       # a minute; when other matches take their turn on the home screen, their pages
      sleep 5; x=""; { read -r x < "$SHOWN"; } 2>/dev/null; [ "$x" = "$SHWAS" ] || fetch_ahead
    done
  done
}
local_time() { # local_time EPOCH -> "YYYY M D HHMM" in the clock's time zone
  if [ "$(date -d @0 +%s 2>/dev/null)" = 0 ]; then set -- $(date -d "@$1" '+%Y %m %d %H%M')
  else   # no "date -d @": today's offset from UTC (an hour out across a clock change)
    set -- $(awk -v t="$1" -v z="$(date +%z)" 'BEGIN {
      o = substr(z, 2, 2) * 3600 + substr(z, 4, 2) * 60; if (substr(z, 1, 1) == "-") o = -o
      t += o; s = t % 86400; n = int(t / 86400) + 2440588
      a = n + 32044; b = int((4 * a + 3) / 146097); c = a - int(146097 * b / 4); d = int((4 * c + 3) / 1461)
      e = c - int(1461 * d / 4); m = int((5 * e + 2) / 153)
      printf "%d %d %d %02d%02d", 100 * b + d - 4800 + int(m / 10), m + 3 - 12 * int(m / 10), e - int((153 * m + 2) / 5) + 1, int(s / 3600), int(s % 3600 / 60) }')
  fi
  echo "$1 $(num "$2") $(num "$3") $4"
}
# next_matches N -> up to N lines "Home v Away|Tomorrow|1:30 AM": first those being played
# ("Home 1 - 0 Away|Live|67'|home's latest scorer|away's|", or "...|||home possession" at 0-0), then a result, then the next ones
# Live matches of the first league in MATCHES come before those of the next. When more of a
# league are being played than fit, the ones shown move on every minute.
# A result gives way as soon as a match is on, and takes one line only: several take turns every minute.
# With a league known, its name is the 7th field, then come the ids of the two teams and the match.
# A 4th field is the minutes left, in the last hour before the start.
# next_matches N LEAGUE|MATCH-ID: only of that league, or only that match.
next_matches() {
  now=$(date +%s); tj=$(jdn "$(date +%Y)" "$(num "$(date +%m)")" "$(num "$(date +%d)")")
  ok=$(cat "$MATCHES_OK" 2>/dev/null); [ $(( now - ${ok:-0} )) -gt 300 ] && old=1 || old=0    # is the score out of date?
  if [ -s "$CRICKFILE" ]; then cat "$MATCHFILE" "$CRICKFILE" 2>/dev/null | sort -t'|' -k1,1n -k13,13; else cat "$MATCHFILE" 2>/dev/null; fi | awk -F'|' -v now="$now" -v n="$1" -v only="$2" -v keep="$RESULTS" "$CRICK_ON"'
    only != "" && substr($13, index($13, ":") + 1) != only && $16 != only { next }
    $13 == "0:cricket" && $5 != "pre" {      # its result keeps the place for an hour, and then takes turns with the others for 3
      if ($5 == "in" ? on(now) : now < $19 + 3600) a[0, ++i[0]] = $0; else if ($5 == "post" && now < $19 + 14400) b[++j] = $0; next }
    $13 == "0:cricket" { if ($1 > now || on(now)) c[++k] = $0; next }
    $5 == "in" { r = substr($13, 1, 1) + 0; if ($1 + 10800 > now) { a[r, ++i[r]] = $0; busy = 1 }; next }
    $5 == "post" { if ($1 + keep > now) b[++j] = $0; next }
    $1 + 6900 > now { c[++k] = $0; if ($1 <= now) busy = 1 }
    END { for (r = 0; r < 10 && n > 0; r++) if (i[r]) {
            m = (i[r] > n) ? n : i[r]; o = (i[r] > m) ? (int(now / 60) * m) % i[r] : 0
            for (x = 0; x < m; x++) print a[r, (x + o) % i[r] + 1]
            n -= m }
          if (j && !busy && n > 0) { print b[int(now / 60) % j + 1]; n-- }
          for (x = 1; x <= k && n > 0; x++) { print c[x]; n-- } }' |
  while IFS= read -r line; do
    IFS='|' read -r e h a ok st hs as c day sh sa ps lg hi ai ev _ <<EOF
$line
EOF
    if [ "$lg" = 0:cricket ] && [ "$st" != pre ]; then
      IFS='|' read -r a b c d _ <<EOF
$(echo "$line" | crick_text)
EOF
      x=$(cat "$CRICK_OK" 2>/dev/null); w=Live; [ "$st" = post ] && w=Over; [ $w = Live ] && [ $(( now - ${x:-0} )) -gt 300 ] && w=Now
      echo "$a|$w|$b|$c|||cricket|$d||$ev"; continue
    fi
    lg=${lg#*:}${hi:+|$hi|$ai${ev:+|$ev}}; tail=${lg:+||||$lg}
    if [ "$st" = in ]; then
      [ "$c" = HT ] && c="Half time"
      if [ $old = 1 ]; then echo "$h $hs - $as $a|Now|score at $(echo "$c" | tr H h)$tail"; elif [ "$hs$as" = 00 ]; then echo "$h 0 - 0 $a|Live|$c|||$(round "$ps")${lg:+|$lg}"
      else echo "$h $hs - $as $a|Live|$c|$sh|$sa|${lg:+|$lg}"; fi
      continue
    fi
    set -- $(local_time "$e"); in=$(( $(jdn "$1" "$2" "$3") - tj ))
    case $in in 0) w=Today;; 1) w=Tomorrow;;
      *) w="$(echo "Sun Mon Tue Wed Thu Fri Sat" | cut -d' ' -f$(( $(dow "$1" "$2" "$3") + 1 ))) $3 $(echo "$MONS" | cut -d' ' -f"$2")";; esac
    [ "$st" = post ] && { echo "$h $hs - $as $a|$w|Full time$tail"; continue; }
    t=$(hm "$4"); [ "$ok" = false ] && t="time to be confirmed"
    if [ "$lg" = "cricket|$hi|$ai|$ev" ] && [ "$ok" != false ]; then
      if [ "$e" -le "$now" ]; then w=Now; t="yet to start"; elif [ $(( e - now )) -gt 3600 ]; then t="$t${sa:+  ·  $sa}"; fi
    elif [ "$e" -le "$now" ]; then w=Now; t="started $t"
    fi
    if [ "$e" -le "$now" ]; then :
    elif [ "$ok" != false ] && [ $(( e - now )) -le 3600 ]; then       # the last hour: with the minutes left
      echo "$h v $a|$w|$t|$(( (e - now + 59) / 60 ))${lg:+|||$lg}"; continue
    fi
    echo "$h v $a|$w|$t$tail"
  done
}
# ---- News (RSS feeds, over HTTPS) ------------------------------------------------------
news_source() { # news_source NAME -> "URL Title"
  case "$1" in
    toi) echo "https://timesofindia.indiatimes.com/rssfeedstopstories.cms Times of India";;
    bbc) echo "https://feeds.bbci.co.uk/news/world/asia/india/rss.xml BBC";;
    bbcworld) echo "https://feeds.bbci.co.uk/news/world/rss.xml BBC";;
    hindu) echo "https://www.thehindu.com/news/national/feeder/default.rss The Hindu";;
    ie) echo "https://indianexpress.com/section/india/feed/ Indian Express";;
    football) echo "https://feeds.bbci.co.uk/sport/football/rss.xml BBC Sport";;
    cricket) echo "https://www.cricinfo.com/rss/content/story/feeds/6.xml ESPNcricinfo";;      # team India
  esac
}
parse_news() { # parse_news TITLE, RSS on stdin -> NEWSFILE lines, the first 12 stories
  tr '\n\r\t' '   ' | LC_ALL=C awk -v src="$1" "$UTC_EPOCH"'
    function tag(s, t,  i) {
      i = index(s, "<" t ">"); if (!i) return ""; s = substr(s, i + length(t) + 2)
      i = index(s, "</" t ">"); return i ? substr(s, 1, i - 1) : "" }
    function clean(s) {
      gsub(/<!\[CDATA\[|\]\]>/, "", s); gsub(/&amp;/, "\\&", s); gsub(/&lt;/, "<", s); gsub(/&gt;/, ">", s)
      gsub(/<[^>]*>/, " ", s); gsub(/&quot;|&#34;|&ldquo;|&rdquo;|&#822[01];/, "\"", s)
      gsub(/&apos;|&#0*39;|&#x27;|&lsquo;|&rsquo;|&#821[67];/, "\047", s); gsub(/&nbsp;|&#160;/, " ", s)
      gsub(/&ndash;|&mdash;|&#821[12];/, "-", s); gsub(/&hellip;|&#8230;/, "...", s); gsub(/&#?[A-Za-z0-9]+;/, "", s)
      # plain quotes and dashes: their widths are known (see textw)
      gsub(/\342\200[\230\231]/, "\047", s); gsub(/\342\200[\234\235]/, "\"", s); gsub(/\342\200[\223\224]/, "-", s)
      gsub(/\342\200\246/, "...", s); gsub(/\342\202\271/, "Rs ", s); gsub(/\302\240/, " ", s); gsub(/\342\200[\213-\217]/, "", s)
      gsub(/[|\\]/, " ", s); gsub(/  +/, " ", s); sub(/^ /, "", s); sub(/ $/, "", s); return s }
    function when(s,  f, m, z) {     # "Fri, 01 Jan 2027 20:36:43 +0530" -> epoch
      if (split(s, f, " ") < 5 || !(m = index("JanFebMarAprMayJunJulAugSepOctNovDec", f[3]))) return 0
      z = (f[6] ~ /^[+-][0-9][0-9][0-9][0-9]$/) ? substr(f[6], 2, 2) * 3600 + substr(f[6], 4, 2) * 60 : 0
      if (substr(f[6], 1, 1) == "-") z = -z
      return ep(sprintf("%d-%02d-%02dT%s", f[4], (m + 2) / 3, f[2], f[5])) - z }
    { all = all $0 }
    END { n = split(all, e, /<item[ >]/)
      for (i = 2; i <= n && k < 12; i++) {
        t = clean(tag(e[i], "title")); d = when(clean(tag(e[i], "pubDate")))
        if (t != "" && d) { printf "%d|%s|%s|%s\n", d, src, t, clean(tag(e[i], "description")); k++ } } }'
}
merge_news() { # the sources take turns; not older than 2 days; first a story with a summary, for the big place
  set --; for n in $NEWS; do [ -s "$NEWSFILE-$n" ] && set -- "$@" "$NEWSFILE-$n"; done
  [ $# -gt 0 ] || return 1
  LC_ALL=C awk -F'|' -v now="$(date +%s)" '
    FNR == 1 { f++ }
    $1 + 172800 > now && !seen[$3]++ { a[f, ++c[f]] = $0; s[f, c[f]] = ($4 != ""); if (c[f] > m) m = c[f] }
    END { for (i = 1; i <= m; i++) for (j = 1; j <= f; j++) if (i <= c[j]) { o[++n] = a[j, i]; if (!top && s[j, i]) top = n }
          if (top) print o[top]
          for (i = 1; i <= n && i <= 12; i++) if (i != top) print o[i] }' "$@" > "$NEWSFILE.tmp"
  if cmp -s "$NEWSFILE.tmp" "$NEWSFILE"; then rm -f "$NEWSFILE.tmp"; else mv "$NEWSFILE.tmp" "$NEWSFILE"; fi
}
update_news() { # fails if a source did not answer; its last stories stay
  miss=0
  for n in $NEWS; do
    u=$(news_source "$n"); [ -n "$u" ] || { log "news: unknown source $n"; continue; }
    fetch "${u%% *}" 2>/dev/null | parse_news "${u#* }" > "$NEWSFILE.part"
    if [ -s "$NEWSFILE.part" ]; then mv "$NEWSFILE.part" "$NEWSFILE-$n"; date +%s > "$NEWS_OK"; else miss=1; log "news: fetch failed ($n)"; fi
  done
  rm -f "$NEWSFILE.part"
  merge_news; [ $miss = 0 ]
}
news_loop() {
  while [ ! -f "$STOP" ]; do
    beat news
    if update_news; then sleep "$NEWS_EVERY"; else sleep 300; fi
  done
}

# ---- Updates over Wi-Fi --------------------------------------------------------------
# Every SYNC_EVERY seconds, ask SYNC_HOST (tools/sync-server.py on a computer) for its
# version: sha256 of the bundle followed by SYNC_KEY. A new version is downloaded,
# checked against that hash (so only the holder of the key can send updates),
# syntax-checked, copied over the extension and the clock restarts. The clock log is
# sent back on each check. Nothing on the Kindle listens for connections.
# If the computer stops answering, its address may have changed: find_host looks for it.
keyed() { { cat "$1"; printf '%s' "$SYNC_KEY"; } | sha256sum | cut -c1-64; }
post_log() {
  f=/tmp/tableclock.logpost
  { tail -n 260 "$SRC/clock.log"; echo "== watchdog.log"; tail -n 80 "$SRC/watchdog.log"; } > "$f" 2>/dev/null
  sz=$(wc -c < "$f")
  h=$(sha256sum "$f" | cut -c1-64); [ "$h" = "$lastpost" ] && return; lastpost=$h
  u="/log?k=$(keyed "$f")"
  if command -v curl >/dev/null 2>&1; then curl -s -m 10 --data-binary @"$f" "http://$SYNC_HOST$u" >/dev/null
  elif wget --help 2>&1 | grep -q post-file; then wget -q -T 10 -O /dev/null --post-file="$f" "http://$SYNC_HOST$u"
  elif command -v nc >/dev/null 2>&1; then
    { printf 'POST %s HTTP/1.0\r\nHost: %s\r\nContent-Length: %s\r\n\r\n' "$u" "${SYNC_HOST%:*}" "$sz"
      cat "$f"; } | nc "${SYNC_HOST%:*}" "${SYNC_HOST##*:}" >/dev/null 2>&1
  fi
}
ask_version() { fetch "http://$1/v" "$2" 2>/dev/null | tr -cd 0-9a-f | cut -c1-64; }
# Ask every address on the Kindle's own network (x.x.x.1-254) for a version, 32 at a time.
# An answer is only a candidate: updates from it must still pass the key check.
find_host() {
  net=$(ifconfig wlan0 2>/dev/null | sed -n 's/.*inet \(addr:\)\{0,1\}\([0-9]*\.[0-9]*\.[0-9]*\)\.[0-9].*/\2/p' | head -n 1)
  [ -n "$net" ] || return 1
  port=${SYNC_HOST##*:}; f=/tmp/tableclock.found; rm -f "$f"; i=1
  while [ $i -le 254 ] && [ ! -s "$f" ] && [ ! -f "$STOP" ]; do
    jobs=""
    while :; do
      { v=$(ask_version "$net.$i:$port" 3); [ ${#v} -eq 64 ] && echo "$net.$i:$port" > "$f"; } &
      jobs="$jobs $!"; i=$((i + 1))
      [ $i -gt 254 ] || [ $((i % 32)) -eq 0 ] && break
    done
    wait $jobs
  done
  [ -s "$f" ] || return 1
  SYNC_HOST=$(cat "$f"); rm -f "$f"
  echo "$CONFHOST $SYNC_HOST" > "$HOSTFILE"
  log "sync: found the computer at $SYNC_HOST"
}
sync_once() {
  v=$(ask_version "$SYNC_HOST" 8)
  [ ${#v} -eq 64 ] || return 1
  post_log
  [ "$v" = "$(cat "$SRC/sync_version" 2>/dev/null)" ] && return 0
  log "sync: new version $(echo "$v" | cut -c1-8)"
  t=/tmp/tableclock.update; rm -rf "$t"; mkdir -p "$t/x"
  fetch "http://$SYNC_HOST/bundle.tar.gz" 60 > "$t/b.tgz" 2>/dev/null
  if [ "$(keyed "$t/b.tgz")" != "$v" ]; then log "sync: bundle failed its check, ignored"
  elif ! gzip -dc "$t/b.tgz" | (cd "$t/x" && tar -xf -); then log "sync: could not unpack"
  elif ! (for f in "$t/x/bin/"*.sh "$t/x/config.sh"; do sh -n "$f" || exit 1; done); then log "sync: the new version has errors, not applied"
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
  # Start where the computer was last found, unless SYNC_HOST was edited since.
  CONFHOST=$SYNC_HOST; found=$(cat "$HOSTFILE" 2>/dev/null)
  [ "${found% *}" = "$CONFHOST" ] && SYNC_HOST=${found#* }
  log "sync: checking $SYNC_HOST every ${SYNC_EVERY}s"
  lastpost=""; miss=0
  while [ ! -f "$STOP" ]; do
    beat sync
    if sync_once; then miss=0
    else   # look for the computer after 3 missed checks, then every 10 (it may just be off)
      miss=$((miss + 1))
      if [ $((miss % 10)) -eq 3 ] && find_host; then miss=0; sync_once; fi
    fi
    sleep "$SYNC_EVERY"
  done
}

# Turn Wi-Fi off and on again, for when the Kindle has dropped off the network and
# doesn't rejoin by itself. Leaves it alone in airplane mode, or when the router still
# answers (then the problem is the internet or the weather service).
wifi_on() { lipc-set-prop com.lab126.cmd wirelessEnable 1 && rm -f "$WIFIOFF"; }
wifi_reconnect() {
  [ -f "$WIFIOFF" ] && wifi_on               # we turned it off ourselves: not airplane mode
  [ "$(lipc-get-prop com.lab126.cmd wirelessEnable 2>/dev/null)" = 1 ] || { log "wifi: off (airplane mode), leaving it"; return; }
  gw=$(route -n 2>/dev/null | awk '$1 == "0.0.0.0" { print $2; exit }')
  if [ -n "$gw" ] && ping -c 3 "$gw" >/dev/null 2>&1; then log "wifi: router answers, not reconnecting"; return; fi
  log "wifi: reconnecting (state $(lipc-get-prop com.lab126.wifid cmState 2>/dev/null))"
  touch "$WIFIOFF" 2>/dev/null || return     # so an interrupted reconnect is finished later
  lipc-set-prop com.lab126.cmd wirelessEnable 0; sleep 5; wifi_on
  k=0
  while [ $k -lt 45 ] && [ "$(lipc-get-prop com.lab126.wifid cmState 2>/dev/null)" != CONNECTED ]; do sleep 1; k=$((k + 1)); done
  log "wifi: state $(lipc-get-prop com.lab126.wifid cmState 2>/dev/null) after ${k}s"
}
weather_loop() { # after a failed fetch retry sooner; reconnect Wi-Fi on the 3rd failure, then about hourly
  fails=0
  while [ ! -f "$STOP" ]; do
    beat weather
    [ -f "$WIFIOFF" ] && { log "wifi: finishing an interrupted reconnect"; wifi_on; }
    if update_weather; then fails=0; check_time; sleep "$WEATHER_EVERY"; continue; fi
    fails=$((fails + 1))
    if [ $((fails % 12)) -eq 3 ]; then wifi_reconnect; sleep 10
    elif [ $fails -lt 3 ]; then sleep 60
    else sleep 300; fi
  done
}
stale() { # "3 h ago" when the weather is over an hour old, else nothing
  _o=$(cat "$WEATHER_OK" 2>/dev/null); [ -n "$_o" ] || return
  _o=$(( ($(date +%s) - _o) / 3600 ))
  if [ $_o -ge 48 ]; then echo "$((_o / 24)) days ago"; elif [ $_o -ge 1 ]; then echo "$_o h ago"; fi
}
condition() { # long name, for the main line
  case "$1" in
    0) echo "Clear";; 1) echo "Mainly clear";; 2) echo "Partly cloudy";; 3) echo "Overcast";;
    45|48) echo "Fog";; 51|53|55|56|57) echo "Drizzle";; 61|63|65|66|67) echo "Rain";;
    71|73|75|77) echo "Snow";; 80|81|82) echo "Showers";; 85|86) echo "Snow showers";;
    95|96|99) echo "Thunderstorm";; *) echo "—";;
  esac
}
icon() { # icon CODE [HHMM]: the symbol in fonts/weather/ for a weather code, now or then; sun or moon by today's sunrise and sunset
  dn=day; now=${2:-$(date +%H%M)}
  if [ -z "$SR" ] || [ -z "$SS" ] || [ "$SR" = "$SS" ]; then [ "$ID" = 0 ] && dn=night     # the sun stays up or down all day
  elif [ "$SR" -lt "$SS" ]; then { [ "$now" -lt "$SR" ] || [ "$now" -ge "$SS" ]; } && dn=night
  else [ "$now" -ge "$SS" ] && [ "$now" -lt "$SR" ] && dn=night; fi                        # sets after midnight
  case "$1" in
    0) echo "clear-$dn";; 1) echo "mostly-$dn";; 2) echo "partly-$dn";; 3) echo cloudy;; 45|48) echo fog;;
    51|53|55) echo drizzle;; 56|57|66|67) echo freezing;; 61) echo rain-light;; 63) echo rain;; 65|82) echo rain-heavy;; 80|81) echo "showers-$dn";;
    71|73|77|85) echo snow;; 75|86) echo snow-heavy;; 95) echo thunder;; 96|99) echo hail;;
  esac
}
load_weather() {
  T=""; TD=""; AQI=""; PM25=""; ID=""; HC=""
  [ -f "$WEATHER" ] && . "$WEATHER"
}

# ---- Calendar -------------------------------------------------------------------
dow() { # day of week (0=Sun) for Y M D, Sakamoto's method
  _y=$1; _m=$2; _d=$3
  [ "$_m" -lt 3 ] && _y=$((_y - 1))
  _t=$(echo "0 3 2 5 0 3 5 1 4 6 2 4" | cut -d' ' -f"$_m")
  echo $(( (_y + _y/4 - _y/100 + _y/400 + _t + _d) % 7 ))
}
slot1() { # calendar column of the 1st of month Y M
  if [ "$WEEK_START" = mon ]; then echo $(( ($(dow "$1" "$2" 1) + 6) % 7 )); else dow "$1" "$2" 1; fi
}
mdays() {
  case "$2" in 1|3|5|7|8|10|12) echo 31;; 4|6|9|11) echo 30;;
    *) if [ $(($1 % 4)) -eq 0 ] && { [ $(($1 % 100)) -ne 0 ] || [ $(($1 % 400)) -eq 0 ]; }; then echo 29; else echo 28; fi;;
  esac
}
# ---- Holidays (a dot under each one, and a line for the next) ----------------------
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
draw_calendar() { # this month, or only this week when matches are shown
  Y=$(date +%Y); M=$(num "$(date +%m)"); D=$(num "$(date +%d)")
  cw=$(( CELL * 7 ))
  i=0
  [ "$WEEK_START" = mon ] && days="M T W T F S S" || days="S M T W T F S"
  for n in $days; do
    x=$(( CX + i * CELL ))
    txt "$MED" "$CDPX" "$CDOW" "$x" $(( W - x - CELL )) c "$n"
    i=$((i + 1))
  done
  px=$CNPX
  [ "$MATCHES" != off ] && { draw_week; return; }
  first=$(slot1 "$Y" "$M"); last=$(mdays "$Y" "$M")
  d=1; slot=$first
  while [ $d -le "$last" ]; do
    col=$(( slot % 7 )); row=$(( slot / 7 ))
    x=$(( CX + col * CELL )); y=$(( CROW + row * CRH ))
    ty=$(( y + (CRH - px) / 2 ))
    if [ $d -eq "$D" ]; then
      s=$TODAY
      img "$DIR/fonts/today/$CSET$ROWS-$d.png" $(( x + (CELL - s) / 2 )) $(( y + (CRH - s) / 2 ))
    else
      txt "$REG" "$px" "$ty" "$x" $(( W - x - CELL )) c "$d"
      [ -f "$HOLFILE" ] && is_holiday "$Y" "$M" "$d" &&
        box $(( y + CRH / 2 + CNPX / 2 + 8 )) $(( x + CELL / 2 - 4 )) 8 8 BLACK
    fi
    d=$((d + 1)); slot=$((slot + 1))
  done
}

draw_week() { # the row of dates of this week; it can reach into the month before or after
  col=0; d=$(( D - ($(slot1 "$Y" "$M") + D - 1) % 7 )); y=$CROW
  while [ $col -lt 7 ]; do
    x=$(( CX + col * CELL )); wy=$Y; wm=$M; wd=$d
    if [ $d -lt 1 ]; then
      wm=$((M - 1)); [ $wm -lt 1 ] && { wm=12; wy=$((Y - 1)); }
      wd=$(( d + $(mdays "$wy" "$wm") ))
    elif [ $d -gt "$(mdays "$Y" "$M")" ]; then
      wd=$(( d - $(mdays "$Y" "$M") )); wm=$((M + 1)); [ $wm -gt 12 ] && { wm=1; wy=$((Y + 1)); }
    fi
    if [ $d -eq "$D" ]; then img "$DIR/fonts/today/landscape4-$d.png" $(( x + (CELL - TODAY) / 2 )) "$y"
    else
      txt "$REG" "$px" $(( y + (CRH - px) / 2 )) "$x" $(( W - x - CELL )) c "$wd"
      [ -f "$HOLFILE" ] && is_holiday "$wy" "$wm" "$wd" && box $(( y + CRH + 4 )) $(( x + CELL / 2 - 4 )) 8 8 BLACK
    fi
    col=$((col + 1)); d=$((d + 1))
  done
}
draw_live() { # under a live match: badge and minute, with each team's latest scorer on its side, or possession
  case "${ps:-0}" in 0|100) ps="";; esac             # not known yet
  [ -n "$sh$sa$ps" ] && [ "$at" = "Half time" ] && at=HT
  bw=$(( LIVEW + 16 + $(textw REG 58 "$at") )); x=$(( ml + (mw - bw) / 2 ))
  if [ -n "$ps" ]; then                               # 58% [bar] 42%, right of the minute
    bar=$(( mw - bw - 34 - 214 )); [ $bar -gt 300 ] && bar=300
    x=$(( ml + (mw - bw - 34 - 214 - bar) / 2 )); bx=$(( x + bw + 34 )); f=$(( bar * ps / 100 ))
    txt "$REG" 50 $(( y + 102 )) "$bx" 0 l "$ps%"; txt "$REG" 50 $(( y + 102 )) $(( bx + bar + 122 )) 0 l "$(( 100 - ps ))%"
    box $(( y + 120 )) $(( bx + 104 )) "$bar" 12 BLACK; box $(( y + 122 )) $(( bx + 104 + f )) $(( bar - f - 2 )) 8 WHITE
  else
    sw=$(( (mw - bw) / 2 - 24 ))                      # room on each side
    [ -n "$sh" ] && draw_scorer "$ml" "$sh"
    [ -n "$sa" ] && draw_scorer $(( ml + mw - sw )) "$sa"
  fi
  img "$DIR/fonts/live.png" "$x" $(( y + 103 )); txt "$REG" 58 $(( y + 96 )) $(( x + LIVEW + 16 )) 0 l "$at"
}
draw_scorer() { # draw_scorer LEFT NAME-AND-MINUTE, centred in sw
  t=$2; p=$(fitpx REG 50 "$sw" "$(plain "$t")")
  [ "$p" -lt 30 ] && { t=$(echo "$t" | sed 's/^\([A-Z]\)[^ -]*-/\1-/'); p=$(fitpx REG 50 "$sw" "$(plain "$t")"); }   # Williams-Barnett -> W-Barnett
  txt "$REG" "$p" $(( y + 140 - p * 794 / 1000 )) "$1" $(( W - $1 - sw )) c "$t"
}
plain() { # without accents, for textw, which only knows ASCII
  echo "$1" | sed 's/á/a/g; s/à/a/g; s/â/a/g; s/ã/a/g; s/ä/a/g; s/å/a/g; s/ă/a/g; s/ą/a/g; s/é/e/g; s/è/e/g; s/ê/e/g; s/ë/e/g; s/ę/e/g; s/ě/e/g; s/ė/e/g; s/í/i/g; s/ì/i/g; s/î/i/g; s/ï/i/g; s/ı/i/g; s/ó/o/g; s/ò/o/g; s/ô/o/g; s/õ/o/g; s/ö/o/g; s/ø/o/g; s/ő/o/g; s/ú/u/g; s/ù/u/g; s/û/u/g; s/ü/u/g; s/ů/u/g; s/ű/u/g; s/ñ/n/g; s/ń/n/g; s/ň/n/g; s/ç/c/g; s/ć/c/g; s/č/c/g; s/š/s/g; s/ş/s/g; s/ș/s/g; s/ś/s/g; s/ž/z/g; s/ź/z/g; s/ż/z/g; s/ý/y/g; s/ÿ/y/g; s/ł/l/g; s/ğ/g/g; s/Á/A/g; s/À/A/g; s/Â/A/g; s/Ã/A/g; s/Ä/A/g; s/Å/A/g; s/É/E/g; s/È/E/g; s/Ê/E/g; s/Ó/O/g; s/Ò/O/g; s/Ô/O/g; s/Ö/O/g; s/Ø/O/g; s/Ú/U/g; s/Ü/U/g; s/Š/S/g; s/Ş/S/g; s/Ś/S/g; s/Ž/Z/g; s/Ż/Z/g; s/Ç/C/g; s/Ć/C/g; s/Č/C/g'
}
draw_matches() { # the next two matches, one above the other: crest, names, crest, and below them when
  touch "$MDRAWN"; MSHOWN=$(next_matches 2); n=$(echo "$MSHOWN" | wc -l)
  echo "$MSHOWN" | cut -d'|' -f10 | tr '\n' '|' > "$SHOWN"
  if [ -z "$MSHOWN" ]; then
    [ -f "$MATCHFILE" ] && t="No matches scheduled" || t="Matches need Wi-Fi"
    txt "$MED" 64 $(( MP + MPH / 2 - 33 )) 0 $(( W - LW )) c "$t"; return
  fi
  ml=$MG; mw=$(( LW - 2 * MG )); mr=$(( W - LW + MG )); y=$(( MP + 4 )); d=$(( MPH - 366 ))
  if [ "$n" -gt 1 ]; then box $(( MP + MPH / 2 - 1 )) "$MG" "$mw" 3 BLACK
  else y=$(( MP + MPH / 4 )); cat "$SHOWN" "$SHOWN" > "$SHOWN.$$" && mv "$SHOWN.$$" "$SHOWN"; fi      # a single one in the middle
  echo "$MSHOWN" | while IFS='|' read -r who day at sh sa ps l hi ai _; do
    cy=$(( y + 52 + d / 3 )); b=$(( y + 134 + d * 5 / 9 ))      # the middle of the two lines
    n=$(plain "$who")
    case "$l$day" in cricketLive|cricketNow|cricketOver) [ -n "$sh" ] && { draw_cricket; y=$(( y + MPH / 2 - 1 )); continue; };; esac
    if has_crests 92; then         # crest, names, crest: centred together
      p=$(fitpx SEMI 100 $(( mw - 2 * CREST - 44 )) "$n"); w=$(textw SEMI "$p" "$n")
      x=$(( ml + (mw - w - 2 * CREST - 44) / 2 ))
      img "$LOGOS/teams/92/$hi.png" "$x" $(( cy - 46 )); img "$LOGOS/teams/92/$ai.png" $(( x + CREST + 44 + w )) $(( cy - 46 ))
      txt "$SEMI" "$p" $(( cy - p * 516 / 1000 )) $(( x + CREST + 22 )) 0 l "$who"
    else p=$(fitpx SEMI 100 "$mw" "$n"); txt "$SEMI" "$p" $(( cy - p * 516 / 1000 )) "$ml" "$mr" c "$who"; fi
    if [ "$day" = Live ]; then y0=$y; y=$(( b - 126 )); draw_live; y=$y0
    else                           # the league's symbol, day and time; in the last hour only the minutes left
      l=${l:-${MATCHES%% *}}; iw=0; [ -f "$LOGOS/$l-mini.png" ] && iw=84
      if [ -n "$sh" ]; then
        x=$(( ml + (mw - iw - 36 - $(textw SEMI 60 "Starts in $sh min")) / 2 ))
        img "$DIR/fonts/soon/$sh.png" $(( x + iw )) $(( b - 29 ))      # an image: white text from FBInk comes out black
      else
        t="$day  ·  $at"; p=$(fitpx REG 66 $(( mw - iw )) "$t"); x=$(( ml + (mw - iw - $(textw REG "$p" "$t")) / 2 ))
        txt "$REG" "$p" $(( b - p * 516 / 1000 )) $(( x + iw )) 0 l "$t"
      fi
      [ $iw -gt 0 ] && img "$LOGOS/$l-mini.png" "$x" $(( b - 35 ))
    fi
    y=$(( y + MPH / 2 - 1 ))
  done
}
has_crests() { [ -n "$hi" ] && [ -f "$LOGOS/teams/$1/$hi.png" ] && [ -f "$LOGOS/teams/$1/$ai.png" ]; }   # has_crests [FOLDER]: both or none
draw_cricket() { # a cricket match that is on or just over: the flag, the score of the team that bats, and below it how it stands
  x=$ml; [ -f "$LOGOS/teams/170/$hi.png" ] && { img "$LOGOS/teams/170/$hi.png" "$x" $(( y + MPH / 4 - 87 )); x=$(( x + 196 )); }
  o=0; [ -n "$at" ] && { o=$(( $(textw REG 62 "$at") + 24 )); rtxt "$REG" REG 62 $(( cy - 32 )) $(( ml + mw )) "$at"; }
  p=$(fitpx SEMI 108 $(( ml + mw - x - o )) "$n"); txt "$SEMI" "$p" $(( cy - p * 516 / 1000 )) "$x" 0 l "$who"
  [ "$day" = Live ] && { img "$DIR/fonts/live.png" "$x" $(( b - 22 )); x=$(( x + LIVEW + 18 )); }
  n=$(plain "$sh"); p=$(fitpx REG 62 $(( ml + mw - x )) "$n"); txt "$REG" "$p" $(( b - p * 516 / 1000 )) "$x" 0 l "$sh"
}
redraw_matches() { # only that section, so a score doesn't redraw the whole screen
  box $(( MP + 6 )) "$MG" $(( LW - 2 * MG )) $(( MPH - 12 )) WHITE
  draw_matches; refresh $(( MP + 6 )) "$MG" $(( LW - 2 * MG )) $(( MPH - 12 ))
}

# ---- Text widths (the Kindle can't measure text, so: advance widths per 1000 px) ----
MED_W="159 208 338 509 464 523 532 192 237 237 390 434 219 365 230 318 521 282 429 429 476 433 446 414 434 446 215 213 434 434 434 401 585 558 494 543 588 468 449 613 564 211 392 533 437 668 568 631 479 651 498 442 492 548 553 780 554 534 467 271 318 271 358 382 233 460 460 387 460 424 320 456 437 185 192 405 183 683 437 448 460 460 337 342 301 411 405 599 404 411 358 259 223 258 434"
REG_W="165 207 318 508 468 525 523 188 241 241 389 431 219 365 231 310 520 275 429 427 474 430 448 417 436 448 215 213 430 431 430 401 595 553 495 546 587 469 449 614 561 205 394 529 438 666 564 630 480 649 500 441 496 542 546 779 549 528 463 269 310 268 360 401 223 463 462 388 463 425 317 459 434 179 183 395 175 678 434 450 462 463 333 339 292 410 406 596 400 408 355 257 221 257 430"
SEMI_W="155 217 350 517 471 533 540 195 241 241 389 440 222 367 234 312 524 291 439 437 479 439 451 417 440 451 223 218 440 440 440 399 593 567 501 544 593 478 459 617 572 222 407 546 441 675 577 635 489 651 508 452 499 552 560 787 561 539 475 274 312 274 364 391 244 467 467 390 467 429 333 460 446 197 204 419 196 688 446 452 467 467 344 352 309 419 415 610 415 417 370 265 231 265 440"
textw() { # textw MED|SEMI|REG PX TEXT -> width in px (no kerning; close enough to place things)
  if [ "$1" = MED ]; then _t=$MED_W; _dg=312; _md=116; elif [ "$1" = SEMI ]; then _t=$SEMI_W; _dg=313; _md=130; else _t=$REG_W; _dg=314; _md=103; fi
  awk -v px="$2" -v s="$3" -v t="$_t" -v dg="$_dg" -v md="$_md" 'BEGIN {
    n = split(t, w, " "); a = " !\"#$%&\047()*+,-./0123456789:;<=>?@ABCDEFGHIJKLMNOPQRSTUVWXYZ[\\]^_`abcdefghijklmnopqrstuvwxyz{|}~"
    for (i = 1; i <= length(s); i++) { c = substr(s, i, 1)
      if (c == "°" || c == "\260") v += dg; else if (c == "·" || c == "\267") v += md
      else if (c == "−" || c == "\342") v += 470; else if (c == "µ" || c == "\265") v += 470; else if (c == "³" || c == "\263") v += 300
      else if ((j = index(a, c)) > 0) v += w[j] }
    printf "%d", v * px / 1000 + 0.5 }'
}
fitpx() { # fitpx MED|SEMI|REG PX MAXW TEXT -> PX, or smaller so the text fits in MAXW
  _w=$(textw "$1" 1000 "$4"); [ "$_w" -gt 0 ] || { echo "$2"; return; }
  _p=$(( $3 * 1000 / _w )); [ "$_p" -lt "$2" ] && echo "$_p" || echo "$2"
}

wraps() { # wraps MED|SEMI|REG PX MAXW LINES TEXT [PX2] -> at most LINES lines no wider than MAXW, "…" if cut
  # PX2: the size of what follows the first \001 in TEXT
  case $1 in MED) _t=$MED_W;; SEMI) _t=$SEMI_W;; *) _t=$REG_W;; esac
  T="$5" LC_ALL=C awk -v px="$2" -v px2="${6:-$2}" -v max="$3" -v lines="$4" -v t="$_t" 'BEGIN {
    n = split(t, w, " "); a = " !\"#$%&\047()*+,-./0123456789:;<=>?@ABCDEFGHIJKLMNOPQRSTUVWXYZ[\\]^_`abcdefghijklmnopqrstuvwxyz{|}~"
    for (i = 1; i <= n; i++) W[substr(a, i, 1)] = w[i]
    for (i = 128; i < 256; i++) W[sprintf("%c", i)] = (i < 192) ? 0 : 560     # other letters: about this wide
    W[sprintf("%c", 194)] = 0; W[sprintf("%c", 183)] = 130; W["\001"] = w[1]      # "·", and a space that holds words together
    m = split(ENVIRON["T"], x, " "); k = 1
    for (i = 1; i <= m; i++) {
      if (l[k] != "" && width(l[k] " " x[i]) > max) k++
      l[k] = (l[k] == "") ? x[i] : l[k] " " x[i] }
    if (k > lines) { k = lines; while (width(l[k] "...") > max && sub(/ [^ ]*$/, "", l[k])) ; sub(/[ ,.:;-]+$/, "", l[k]); l[k] = l[k] "…" }
    for (i = 1; i <= k; i++) print l[i] }
    function width(s,  i, v, c, p) { p = px; for (i = 1; i <= length(s); i++) { c = substr(s, i, 1); if (c == "\001") p = px2; v += W[c] * p }; return v / 1000 }'
}
para() { # para FONT MED|SEMI|REG PX TOP LEFT MAXW LINES LINE-HEIGHT TEXT: a wrapped text; sets PY1, its end
  _f=$1; _px=$3; _y=$4; _x=$5; _lh=$8; _ls=$(wraps "$2" "$3" "$6" "$7" "$9")
  while IFS= read -r _w; do [ -n "$_w" ] && { txt "$_f" "$_px" "$_y" "$_x" 0 l "$_w"; _y=$(( _y + _lh )); }; done <<EOF
$_ls
EOF
  PY1=$_y
}

# ---- News on the main screen: a headline across the bottom, another one every minute ----
ago() { # ago EPOCH -> "5 min ago"
  _o=$(( ($(date +%s) - $1) / 60 ))
  if [ $_o -lt 1 ]; then echo "just now"; elif [ $_o -lt 60 ]; then echo "$_o min ago"
  elif [ $_o -lt 1440 ]; then echo "$((_o / 60)) h ago"; elif [ $_o -lt 2880 ]; then echo "1 day ago"; else echo "$((_o / 1440)) days ago"; fi
}
draw_news() {
  nw=$(( W - 2 * MG )); nh=$(( NH - 12 ))
  box $(( NY + 6 )) "$MG" "$nw" "$nh" WHITE
  awk -v now="$(date +%s)" '{ l[NR] = $0 } END { if (NR) print l[int(now / 60) % NR + 1] }' "$NEWSFILE" 2>/dev/null > "$NEWSSHOWN"
  x=$(trouble); [ -n "$x" ] && echo "$x" > "$NEWSSHOWN"
  IFS='|' read -r e src t sum < "$NEWSSHOWN"
  [ -n "$t" ] || { txt "$MED" 64 $(( NY + 6 + (nh - 64) / 2 )) 0 0 c "News needs Wi-Fi"; return; }
  if [ "$src" = Clock ]; then p=$(fitpx SEMI 86 $(( nw - 12 )) "$t"); txt "$SEMI" "$p" $(( NY + NH / 2 - p * 516 / 1000 )) 0 0 c "$t"; return; fi
  by="$src  ·  $(ago "$e")"
  # The source and time follow the headline, smaller and lighter, always on the same line as its last word.
  sp=$(printf '\001'); by=$(echo "  ·  $by" | tr ' ' "$sp"); t0w=$t
  while :; do
    for x in "86 2 78" "83 2 78" "80 2 78" "77 2 77" "74 2 76" "71 2 75" "68 2 74" "62 2 72" "56 3 52"; do      # px, lines, line height: the largest that fits
      set -- $x; bp=$(( $1 * 7 / 10 )); [ $bp -lt 46 ] && bp=46        # px of the source and time
      l=$(wraps MED "$1" $(( nw - 12 )) 9 "$t$by" $bp); n=$(echo "$l" | wc -l); z=$(echo "$l" | tail -n 1)
      zw=$(( $(textw MED "$1" "${z%%"$sp"*}  ") + $(textw REG $bp "$(echo "${z#*"$sp"}" | tr "$sp" ' ')") ))
      [ "$n" -le "$2" ] && [ $zw -le $(( nw - 12 )) ] && break 2
    done
    case "$t0w" in *" "*) ;; *) break;; esac
    t0w=${t0w% *}; t="$t0w…"                                     # too long even then: shorten it
  done
  for x in 50 58 66 74 82 90; do                                 # even lines: the narrowest that needs no more of them
    m=$(wraps MED "$1" $(( nw * x / 100 )) 9 "$t$by" $bp); [ "$(echo "$m" | wc -l)" -le "$n" ] && { l=$m; break; }
  done
  y=$(( NY + 3 + (nh - n * $3 + $3 - $1) / 2 )); OVER=-O       # the lines are close: no strip over the one above
  echo "$l" | while IFS= read -r x; do
    case "$x" in
      *"·$sp"*) a=$(echo "${x%%"·$sp"*}" | tr "$sp" ' '); b=$(echo "·$sp${x#*"·$sp"}" | tr "$sp" ' '); aw=$(textw MED "$1" "$a")
        lx=$(( MG + (nw - aw - $(textw REG $bp "$b")) / 2 )); [ $lx -lt "$MG" ] && lx=$MG
        txt "$MED" "$1" "$y" "$lx" 0 l "$a"; txt "$REG" $bp $(( y + ($1 - bp) * 794 / 1000 )) $(( lx + aw )) 0 l "$b";;
      *) txt "$MED" "$1" "$y" "$MG" "$MG" c "$x";;
    esac
    y=$(( y + $3 ))
  done
  OVER=""
}
refresh_news() { refresh $(( NY + 6 )) "$MG" $(( W - 2 * MG )) $(( NH - 12 )); }

# ---- Cards: weather (with today's range), air quality, next holiday ------
rain_at() { # the hour ("16") from which rain is likely in the next 12 hours; nothing if it rains now, or won't
  case "$C" in 5[1-9]|6[1-7]|8[0-2]|9[5-9]) return;; esac
  echo "$HH|$HP" | awk -F'|' -v now="$(date +%H)" '{ n = split($1, h, " "); split($2, p, " "); for (i = 1; i <= n && h[i] + 0 != now + 0; i++) ; if (i > n) i = 1
    for (; i <= n; i++) if (p[i] != "-" && p[i] + 0 >= 50) { print h[i]; exit } }'
}
card_lines() { # card_lines TOP HEIGHT BIGFONT BIGPX BIGTEXT LINE1 LINE2 [IMAGE]: three lines, centred in the card; the image (104 px) left of the small ones
  _c=$1; _ch=$2; shift 2; _p=$(fitpx MED "$2" "$KW" "$3")
  _a=74; _b=64; _g=$(( _p * 20 / 100 + 12 ))       # text px of the two small lines; room below the big one for a "y"
  _h=$(( _p * 556 / 1000 + _g + _a * 556 / 1000 + 24 + _b * 556 / 1000 ))   # glyph heights + gaps
  _y=$(( _c + (_ch - _h) / 2 - 4 + _p * 556 / 1000 ))    # the baseline of each line in turn
  txt "$1" "$_p" $(( _y - _p * 794 / 1000 )) "$KX" $(( W - KX - KW )) c "$3"
  _y=$(( _y + _g + _a * 556 / 1000 )); _cl=$KX; _cw=$KW
  if [ -n "$6" ]; then                             # the small lines in what the image leaves, all of it centred
    _cw=$(textw MED $_a "$4"); _q=$(textw REG $_b "$5"); [ "$_q" -gt "$_cw" ] && _cw=$_q; [ "$_cw" -gt $(( KW - 130 )) ] && _cw=$(( KW - 130 ))
    _cl=$(( KX + (KW - 130 - _cw) / 2 )); img "$DIR/fonts/$6.png" $_cl $(( _y + (24 + (_b - _a) * 556 / 1000) / 2 - 52 )); _cl=$(( _cl + 130 ))
  fi
  _q=$(fitpx MED $_a "$_cw" "$4"); [ -n "$4" ] && txt "$MED" "$_q" $(( _y - _q * 794 / 1000 )) $_cl $(( W - _cl - _cw )) c "$4"
  _y=$(( _y + 24 + _b * 556 / 1000 )); _q=$(fitpx REG $_b "$_cw" "$5")
  [ -n "$5" ] && txt "$REG" "$_q" $(( _y - _q * 794 / 1000 )) $_cl $(( W - _cl - _cw )) c "$5"
}
big_temp() { # big_temp PX TOP LEFT: "8.2°" with a small decimal under the degree sign, so it is no wider than "8°"; sets tw
  tt=${TD%.*}; tw=$(textw MED "$1" "${tt}°"); _d=$(( $1 * 2 / 5 ))
  txt "$MED" "$1" "$2" "$3" 0 l "${tt}°"
  txt "$MED" "$_d" $(( $2 + ($1 - _d) * 794 / 1000 )) $(( $3 + $(textw MED "$1" "$tt") )) 0 l ".${TD#*.}"   # same baseline
}
draw_temp() { # draw_temp BASELINE LEFT: the same at 244 px, from the images in fonts/temp
  _t=${TD%.*}; _x=$2
  while [ -n "$_t" ]; do
    _d=${_t%"${_t#?}"}; _t=${_t#?}; _n=$_d; [ "$_d" = - ] && _n=minus
    img "$DIR/fonts/temp/$_n.png" "$_x" $(( $1 - 143 )); _x=$(( _x + $(textw MED 244 "$_d") ))
  done
  img "$DIR/fonts/temp/degree.png" "$_x" $(( $1 - 143 ))
  txt "$MED" 97 $(( $1 - 77 )) "$_x" 0 l ".${TD#*.}"
}
draw_cards() {
  load_weather; OVER=-O                           # over the frames, not on a white strip that would cut them
  panel 6 "$FR" "$FRW" "$WH"
  [ $C2H -gt 0 ] && panel "$C2" "$FR" "$FRW" "$C2H"
  [ $C3H -gt 0 ] && panel "$C3" "$FR" "$FRW" "$C3H"
  # weather: symbol and temperature, then low - high and humidity
  if [ -n "$T" ]; then
    y=$(( 6 + (WH - 226) / 2 )); ic=$(icon "$C"); iw=0; [ -n "$ic" ] && iw=168        # the symbol (156 x 154) and the gap after it
    p=$(fitpx MED 244 $(( KW - iw )) "${TD%.*}°"); [ "$p" -lt 244 ] && [ "$p" -gt 210 ] && p=210     # as text it must start below the top edge
    x=$(( KX + (KW - iw - $(textw MED "$p" "${TD%.*}°")) / 2 ))
    [ -n "$ic" ] && img "$DIR/fonts/weather/$ic.png" "$x" $(( y - 9 ))
    if [ "$p" = 244 ]; then draw_temp $(( y + 136 )) $(( x + iw )); else big_temp "$p" $(( y + 136 - p * 794 / 1000 )) $(( x + iw )); fi
    if [ -n "$STALE" ]; then t="Updated $STALE"; p=$(fitpx MED 80 "$KW" "$t"); txt "$MED" "$p" $(( y + 226 - p * 794 / 1000 )) "$KX" $(( W - KX - KW )) c "$t"
    else
      # Rain on its way: an umbrella (56 and 12) and the hour in place of the humidity.
      hm="${HU}%"; im=drop; hw=48; r=$(rain_at); [ -n "$r" ] && { hm=$(hlabel "$r"); im=umbrella; hw=68; [ "$(num "$r")" = "$(num "$(date +%H)")" ] && hm=Soon; }
      p=80      # low, a dash (36 and 2 x 20), high, a gap (50), the drop (34 and 14), humidity
      while :; do lw=$(textw MED $p "${LO}°"); rw=$(textw MED $p "${HI}°"); t=$(( lw + rw + 126 + hw + $(textw MED $p "$hm") )); [ $t -le "$KW" ] || [ $p -le 40 ] && break; p=$(( p - 4 )); done
      x=$(( KX + (KW - t) / 2 )); t=$(( y + 226 - p * 794 / 1000 ))
      txt "$MED" $p $t $x 0 l "${LO}°"; x=$(( x + lw + 20 )); box $(( y + 202 )) $x 36 7 BLACK; x=$(( x + 56 ))
      txt "$MED" $p $t $x 0 l "${HI}°"; x=$(( x + rw + 50 )); img "$DIR/fonts/$im.png" $x $(( y + 177 ))
      txt "$MED" $p $t $(( x + hw )) 0 l "$hm"
    fi
  else
    card_lines 6 "$WH" "$MED" 140 "--°" "Weather needs Wi-Fi" ""
  fi
  # air quality, or a countdown to a chosen day
  if [ "$MIDDLE_CARD" = countdown ]; then
    draw_countdown
  elif [ -n "$AQI" ]; then
    card_lines "$C2" "$C2H" "$MED" 164 "AQI $AQI" "$AQICAT" "${PM25:+PM2.5 $PM25}"
  fi
  # next holiday
  if [ -f "$HOLFILE" ]; then
    Y=$(date +%Y); M=$(num "$(date +%m)"); D=$(num "$(date +%d)")
    if next_holiday; then
      case $HIN in 0) w="Today";; 1) w="Tomorrow";; *) w="in $HIN days";; esac
      card_lines "$C3" "$C3H" "$MED" 140 "$HNAME" "$HDAY" "$w" "holidays/$(hol_icon "$HNAME")"
    else
      card_lines "$C3" "$C3H" "$MED" 140 "Holidays" "List needs updating" ""
    fi
  fi
  OVER=""
}

# ---- Countdown to a chosen day (the middle card, when MIDDLE_CARD=countdown) ---------
MONS="Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec"
countdown() { # sets CY CM CD (the day) and CIN (days away); fails if none is set or it has passed
  _c=$(cat "$CDFILE" 2>/dev/null | tr -cd 0-9-)
  case "$_c" in [0-9][0-9][0-9][0-9]-[0-9]*-[0-9]*) ;; *) return 1;; esac
  CY=${_c%%-*}; CM=${_c#*-}; CM=$(num "${CM%-*}"); CD=$(num "${_c##*-}")
  Y=$(date +%Y); M=$(num "$(date +%m)"); D=$(num "$(date +%d)")
  CIN=$(( $(jdn "$CY" "$CM" "$CD") - $(jdn "$Y" "$M" "$D") ))
  [ "$CIN" -ge 0 ]
}
draw_countdown() {
  if ! countdown; then card_lines "$C2" "$C2H" "$MED" 164 "Countdown" "Tap to pick a day" ""; return; fi
  cday="$(echo "Sun Mon Tue Wed Thu Fri Sat" | cut -d' ' -f$(( $(dow "$CY" "$CM" "$CD") + 1 ))) $CD $(echo "$MONS" | cut -d' ' -f"$CM") $CY"
  case $CIN in
    0) big="Today";; 1) big="1 day";; *) big="$CIN days";;
  esac
  cd_sub
  card_lines "$C2" "$C2H" "$MED" 164 "$big" "$cday" "$sub"
}
cd_sub() { # sets sub, after countdown: the holiday it is, or the time in weeks
  sub=""; [ -f "$HOLFILE" ] && sub=$(grep "^$(printf '%04d-%02d-%02d' "$CY" "$CM" "$CD") " "$HOLFILE" | head -1 | cut -d' ' -f2-)
  if [ -z "$sub" ] && [ "$CIN" -ge 7 ]; then
    wk=$(( CIN / 7 )); dd=$(( CIN % 7 ))
    sub="$wk week"; [ $wk -gt 1 ] && sub="${sub}s"
    [ $dd -gt 0 ] && { sub="$sub, $dd day"; [ $dd -gt 1 ] && sub="${sub}s"; }
  fi
}

# ---- Full-screen views: tap a section of the screen to see more ----------
# Each view fills the screen; any tap (or VIEW_TIMEOUT seconds) brings the clock back.
VW_M=56                                            # outer margin of the views
rtxt() { # rtxt FONT MED|REG PX TOP RIGHT-EDGE TEXT: right-aligned text
  txt "$1" "$3" "$4" $(( $5 - $(textw "$2" "$3" "$6") )) 0 l "$6"
}
wrap() { # wrap MED|REG PX MAXW TEXT -> the text as lines no wider than MAXW
  _l=""
  for _w in $4; do
    _t="${_l:+$_l }$_w"
    if [ -n "$_l" ] && [ "$(textw "$1" "$2" "$_t")" -gt "$3" ]; then echo "$_l"; _l=$_w; else _l=$_t; fi
  done
  [ -n "$_l" ] && echo "$_l"
}
hm() { # hm HHMM -> "6:58 AM" (or "06:58" with H24)
  _h=$(num "$(echo "$1" | cut -c1-2)"); _m=$(echo "$1" | cut -c3-4)
  if [ "$H24" = 1 ]; then printf '%02d:%s' "$_h" "$_m"
  else _a=AM; [ "$_h" -ge 12 ] && _a=PM; _h=$(( (_h + 11) % 12 + 1 )); echo "$_h:$_m $_a"; fi
}
hlabel() { # hlabel HH -> "3 PM" (or "15:00")
  _h=$(num "$1")
  if [ "$H24" = 1 ]; then printf '%02d:00' "$_h"
  else _a=AM; [ "$_h" -ge 12 ] && _a=PM; echo "$(( (_h + 11) % 12 + 1 )) $_a"; fi
}
word() { echo "$2" | awk -v n="$1" '{ print $n }'; }   # word N LIST
view_title() { # view_title TITLE [HINT]: heading, a hint on the right, a line under both
  txt "$SEMI" 64 30 "$VW_M" 0 l "$1"
  rtxt "$REG" REG 42 46 $(( W - VW_M )) "${2:-Tap anywhere to go back}"
  box 124 "$VW_M" $(( W - 2 * VW_M )) 3 BLACK
}
nodata() { txt "$MED" 72 480 0 0 c "$1"; }

# ---- The page of the time: clock, stopwatch and timer, with tabs below ------------------
# They count by the uptime, so that correcting the Kindle's time doesn't change them. All
# state is in SWFILE and TMFILE: taps change those at once, the main loop draws what they say.
up() { # sets NOWT, tenths of a second since the Kindle was started
  if { read -r _u _x < "$UPTIME"; } 2>/dev/null; then _u=${_u%?}; NOWT=${_u%.*}${_u#*.}
  else NOWT=$(( $(date +%s) % 100000000 * 10 )); fi
}
put() { echo "$2" > "$1.$$" && mv "$1.$$" "$1"; }      # put FILE TEXT, never half written
sw_state() { # sets SS_ (on | off) and SV, the elapsed tenths
  SS_=off; SV=0; { read -r SS_ SV < "$SWFILE"; } 2>/dev/null
  up; [ "$SS_" = on ] && SV=$(( NOWT - SV )); [ "${SV:-0}" -ge 0 ] || { SS_=off; SV=0; }; return 0
}
timer_state() { # sets TS (on | off | set), TV and TM (minutes)
  TS=set; TV=0; TM=10; { read -r TS TV TM < "$TMFILE"; } 2>/dev/null
  up; [ "$TS" = on ] && [ $(( TV - NOWT )) -gt 60000 ] && { TS=set; TV=0; }      # left from before the Kindle was restarted
  return 0
}
count() { # count SECONDS [HOURS]: sets CT, "03:27"; with HOURS "1:03:27" from an hour on
  _m=$(( $1 / 60 )); _s=$(( $1 % 60 )); _h=""
  [ -n "$2" ] && [ $_m -ge 60 ] && { _h=$(( _m / 60 % 100 )):; _m=$(( _m % 60 )); }
  [ $_m -lt 10 ] && _m=0$_m; [ $_s -lt 10 ] && _s=0$_s; CT=$_h$_m:$_s
}
timer_left() { # sets CT, after timer_state
  case $TS in on) _l=$(( (TV - NOWT + 9) / 10 )); [ $_l -ge 0 ] || _l=0;; off) _l=$(( (TV + 9) / 10 ));; *) _l=$(( TM * 60 ));; esac; count $_l
}
digits() { # digits FOLDER TOP TEXT [OLD]: large, centred; with OLD, of the same length, only what differs from it, shown at once
  if [ "$1" = big ]; then _dw=248; _cw=117; elif [ "$1" = huge ]; then _dw=312; _cw=148; else _dw=193; _cw=91; fi
  _t=$3; _o=$4; _n=${#3}; case $3 in *:*:*) _k=2;; *:*) _k=1;; *) _k=0;; esac; _x=$(( (W - (_n - _k) * _dw - _k * _cw) / 2 ))
  while [ -n "$_t" ]; do
    _c=${_t%"${_t#?}"}; _t=${_t#?}; _q=${_o%"${_o#?}"}; _o=${_o#?}; _w=$_dw; _f=$_c; [ "$_c" = : ] && { _w=$_cw; _f=colon; }
    if [ -z "$4" ]; then img "$DIR/fonts/$1/$_f.png" "$_x" "$2"
    elif [ "$_c" != "$_q" ]; then "$FBINK" -q -W DU -g file="$DIR/fonts/$1/$_f.png",x=$_x,y=$2; fi
    _x=$(( _x + _w ))
  done
}
button() { # button TOP LEFT WIDTH HEIGHT PX TEXT [on]: on = white on black
  _b=frames; _v=""; [ -n "$7" ] && { _b=buttons; _v=white; }
  img "$DIR/fonts/$_b/$3x$4.png" "$2" "$1"; OVER=-O
  txt "$SEMI" "$5" $(( $1 + $4 / 2 - $5 * 516 / 1000 )) "$2" $(( W - $2 - $3 )) c "$6" $_v; OVER=""
}
tabs() { # tabs NAME
  _i=6
  for _e in time:Clock stopwatch:Stopwatch timer:Timer main:Close; do
    _a=""; [ "${_e%:*}" = "$1" ] && _a=on
    button 946 $_i 352 120 74 "${_e#*:}" $_a; _i=$(( _i + 361 + (_i == 367) ))
  done
}
tool_head() { # the time and the date, above the stopwatch and the timer
  box 0 0 "$W" 112 WHITE
  txt "$SEMI" 80 14 0 0 c "$(hm "$(date +%H%M)")  ·  $(date '+%A, ')$(num "$(date +%d)")$(date '+ %B')"
  box 112 6 1436 4 BLACK
}
tool_digits() { # tool_digits [OLD]: the stopwatch or the timer (VT); sets CT
  if [ "$VT" = stopwatch ]; then sw_state; count $(( SV / 10 )) hours; else timer_state; timer_left; fi
  if [ "$VT$TS" = timerset ]; then digits time 150 "$CT"
  elif [ ${#CT} = 5 ]; then digits big 202 "$CT" "$1"
  else digits time 254 "$CT" "$1"; fi
}
tool_body() { # the digits and the buttons
  VT=$1; box 116 0 "$W" 820 WHITE; tool_digits; SHOWNT=$CT; r=Reset
  if [ "$VT" = stopwatch ]; then k=$SS_; [ "$SS_$SV" = off0 ] && k=set; else k=$TS; r=Cancel; fi
  case $k in
    on) button 740 6 713 150 96 Pause on; button 740 729 713 150 96 $r;;
    off) button 740 6 713 150 96 Resume on; button 740 729 713 150 96 $r;;
    *) button 740 6 1436 150 96 Start on
      [ "$VT" = timer ] && { button 223 6 260 200 180 "−"; button 223 1182 260 200 180 "+"; i=6
        for m in $PRESETS; do a=""; [ "$m" = "$TM" ] && a=on; button 545 $i 231 150 72 "$m min" $a; i=$(( i + 241 )); done; };;
  esac
}
PRESETS="1 5 10 15 30 60"
view_stopwatch() { tool_head; tool_body stopwatch; tabs stopwatch; }
view_timer() { tool_head; tool_body timer; tabs timer; }
tool_again() { # after one of its buttons: at once in black and white; the greys follow when no digits are moving (else with tool_minute)
  tool_body "$VIEW"; refresh fast 116 0 "$W" 820
  case $VIEW$SS_$TS in stopwatchon*|timer*on) ;; *) refresh soft 116 0 "$W" 820;; esac
  clean_soon
}
tool_minute() { # a new minute: the time above, and the digits once more at full quality, against traces
  VT=$VIEW; tool_head; tool_digits; SHOWNT=$CT; refresh 0 0 "$W" 730
}
view_timeup() { # view_timeup [white]: the end of the timer; tick makes it flash
  timer_state; c=white; [ -n "$1" ] && c=""; b=BLACK; [ -n "$1" ] && b=WHITE; OVER=-O
  box 0 0 "$W" "$H" $b
  txt "$BEBAS" 700 10 0 0 c "00:00" $c
  txt "$SEMI" 164 606 0 0 c "Time's up" $c
  e=$(local_time $(( $(date +%s) - (NOWT - TV) / 10 )))
  txt "$REG" 88 786 0 0 c "$TM min timer  ·  $(hm "${e##* }")" $c
  txt "$REG" 70 944 0 0 c "Tap anywhere to stop" $c; OVER=""
}
tick() { # every round of the main loop: moves the stopwatch and the timer on; fails when the timer has just ended
  timer_state; sw_state
  if [ "$TS" = on ] && [ "$NOWT" -ge "$TV" ] && [ "$VIEW" != timeup ]; then
    log "timer: $TM min are over"; FLASHES=0; FLASHAT=$(( NOWT + 10 )); echo timeup > "$VIEWFLAG"; return 1
  fi
  case $VIEW in
    stopwatch|timer) VT=$VIEW
      case $VT$SS_$TS in stopwatchon*|timer*on) VIEWAT=$(date +%s);; *) return 0;; esac      # stays while it runs
      if [ "$VT" = stopwatch ]; then count $(( SV / 10 )) hours; else timer_left; fi
      if [ ${#CT} != ${#SHOWNT} ]; then tool_again                                           # an hour: one more digit
      elif [ "$CT" != "$SHOWNT" ]; then tool_digits "$SHOWNT"; SHOWNT=$CT; fi;;
    timeup) VIEWAT=$(date +%s)                                                               # every second for 5 minutes, then every 10
      if [ "$NOWT" -ge "${FLASHAT:-0}" ]; then
        FLASHES=$(( ${FLASHES:-0} + 1 )); FLASHAT=$(( NOWT + (FLASHES < 300 ? 10 : 100) ))
        if [ $(( FLASHES % 2 )) = 1 ]; then view_timeup white; else view_timeup; fi; refresh fast
      fi;;
    main) _b=off; [ "$TS" != set ] && _b=on; [ -n "$BADGE" ] && _b=$_b.; [ "$SS_" = on ] && _b=$_b-on; [ -n "$SWBADGE" ] && _b=$_b.
      case $_b in off|on.|off-on.|on.-on.) ;; *) draw_time; refresh_time; return 0;; esac          # one has come or gone: the date makes room
      if [ "$TS" = on ]; then timer_left; [ "Timer $CT" = "$BADGE" ] || { draw_badge; refresh fast "$BDY" 414 480 66; }; fi
      if [ "$SS_" = on ]; then sw_time; [ "$CT" = "$SWBADGE" ] || { draw_swbadge; refresh fast "$BDY" 414 480 66; }; fi;;
  esac
  return 0
}
tool_tap() { # tool_tap VIEW X Y: a tap on the page of the time; prints the view to show (nothing: no change). Fails on other pages
  case $1 in
    timeup) timer_state; put "$TMFILE" "set 0 $TM"; echo main; return 0;;
    time|stopwatch|timer) ;;
    *) return 1;;
  esac
  if [ "$3" -ge 930 ]; then
    case $(( $2 * 4 / W )) in 0) echo time;; 1) echo stopwatch;; 2) echo timer;; *) echo main;; esac; return 0
  fi
  [ "$1" = time ] && { echo main; return 0; }
  l=0; [ "$2" -lt $(( W / 2 )) ] && l=1; b=0; [ "$3" -ge 725 ] && [ "$3" -lt 905 ] && b=1
  if [ "$1" = stopwatch ]; then
    [ $b = 1 ] || return 0
    sw_state
    if [ "$SS_" = on ] && [ $l = 1 ]; then put "$SWFILE" "off $SV"
    elif [ $l = 0 ] && [ "$SS_$SV" != off0 ]; then put "$SWFILE" "off 0"
    else put "$SWFILE" "on $(( NOWT - SV ))"; fi
    echo stopwatch; return 0
  fi
  timer_state
  if [ "$TS" != set ]; then
    [ $b = 1 ] || return 0
    if [ $l = 0 ]; then put "$TMFILE" "set 0 $TM"
    elif [ "$TS" = on ]; then put "$TMFILE" "off $(( TV - NOWT )) $TM"
    else put "$TMFILE" "on $(( NOWT + TV )) $TM"; fi
  elif [ $b = 1 ]; then put "$TMFILE" "on $(( NOWT + TM * 600 )) $TM"
  else
    m=$TM
    if [ "$3" -ge 530 ] && [ "$3" -lt 710 ]; then m=$(word $(( $2 * 6 / W + 1 )) "$PRESETS")
    elif [ "$3" -lt 530 ] && [ "$3" -ge 130 ] && [ "$2" -lt 290 ]; then m=$(( TM > 10 ? TM - 5 : TM - 1 ))       # by 1 up to 10, then by 5
    elif [ "$3" -lt 530 ] && [ "$3" -ge 130 ] && [ "$2" -ge 1158 ]; then m=$(( TM < 10 ? TM + 1 : TM + 5 )); fi
    [ "$m" -ge 1 ] && [ "$m" -le 95 ] && [ "$m" != "$TM" ] || return 0
    put "$TMFILE" "set 0 $m"
  fi
  echo timer
}

view_time() {
  if [ "$H24" = 1 ]; then hh=$(date +%H); ap=""; else hh=$(num "$(date +%I)"); ap="  ·  $(date +%p)"; fi
  digits big 20 "$hh:$(date +%M)"
  txt "$SEMI" 104 508 0 0 c "$(date '+%A, ')$(num "$(date +%d)")$(date '+ %B %Y')$ap"
  y=$(date +%Y); doy=$(num "$(date +%j)"); len=365
  if [ $((y % 4)) -eq 0 ] && { [ $((y % 100)) -ne 0 ] || [ $((y % 400)) -eq 0 ]; }; then len=366; fi
  left=$(( len - doy ))
  case $left in 0) lt="last day of the year";; 1) lt="1 day left";; *) lt="$left days left";; esac
  txt "$REG" 72 642 0 0 c "Week $(num "$(date +%V)")  ·  Day $doy of $len  ·  $lt"
  load_weather
  if [ -n "$SR" ] && [ -n "$SS" ]; then
    m=$(( $(num "$(echo "$SS" | cut -c1-2)") * 60 + $(num "$(echo "$SS" | cut -c3-4)") - $(num "$(echo "$SR" | cut -c1-2)") * 60 - $(num "$(echo "$SR" | cut -c3-4)") ))
    txt "$REG" 72 740 0 0 c "Sunrise $(hm "$SR")  ·  Sunset $(hm "$SS")"
    txt "$REG" 72 838 0 0 c "$((m / 60)) h $((m % 60)) min of daylight"
  fi
  tabs time
}
mid() { # mid MED|SEMI|REG PX Y LEFT WIDTH TEXT [l]: capitals centred on Y; smaller if need be; centred in WIDTH, or l = left
  case $1 in MED) _f=$MED;; SEMI) _f=$SEMI;; *) _f=$REG;; esac
  _p=$(fitpx "$1" "$2" "$5" "$6"); txt "$_f" "$_p" $(( $3 - _p * 516 / 1000 )) "$4" $(( ${7:+0 *} (W - $4 - $5) )) "${7:-c}" "$6"
}
minus() { case "$1" in -*) echo "−${1#-}";; *) echo "$1";; esac; }      # minus NUMBER: with a real minus sign
view_weather() {
  load_weather
  [ -n "$T" ] || { view_title "Weather"; nodata "Weather needs Wi-Fi"; return; }
  OVER=-O; st=$(stale)
  # now: the symbol and the temperature, and below them in words
  panel 6 6 900 614; ic=$(icon "$C"); iw=0; [ -n "$ic" ] && iw=340
  p=$(fitpx MED 320 $(( 840 - iw )) "${TD%.*}°"); x=$(( 6 + (900 - iw - $(textw MED "$p" "${TD%.*}°")) / 2 ))
  [ -n "$ic" ] && img "$DIR/fonts/weather-large/$ic.png" "$x" 38
  big_temp "$p" $(( 190 - p * 516 / 1000 )) $(( x + iw ))
  mid SEMI 106 410 36 840 "$(condition "$C")"
  if [ -n "$st" ]; then mid REG 78 492 36 840 "Updated $st"; else mid REG 78 492 36 840 "Feels like $(minus "$FLD")°"; fi
  mid REG 78 570 36 840 "Low $(minus "$LOD")°  ·  High $(minus "$HID")°"
  # the next three days
  i=2
  while [ $i -le 4 ]; do
    d=$(word $i "$DD"); [ -n "$d" ] || break
    y=$(( 6 + (i - 2) * 208 )); panel "$y" 918 524 198
    dn=$(echo "Sunday Monday Tuesday Wednesday Thursday Friday Saturday" | cut -d' ' -f$(( $(dow "${d%%-*}" "$(num "$(echo "$d" | cut -c6-7)")" "$(num "${d##*-}")") + 1 )))
    [ $i = 2 ] && dn=Tomorrow
    ic=$(icon "$(word $i "$DC")" 1200); [ -n "$ic" ] && img "$DIR/fonts/weather-small/$ic.png" 938 $(( y + 40 ))
    mid SEMI 68 $(( y + 56 )) 1080 340 "$dn" l
    mid MED 70 $(( y + 138 )) 1080 196 "$(minus "$(word $i "$DHI")")° / $(minus "$(word $i "$DLO")")°" l
    p=$(word $i "$DP"); [ "$p" = - ] && p=0
    img "$DIR/fonts/drop.png" 1290 $(( y + 111 )); mid REG 56 $(( y + 138 )) 1334 96 "$p%" l
    i=$((i + 1))
  done
  # the next 12 hours in steps of two: the worse weather and the higher chance of rain of both hours
  panel 632 6 1436 292; cw=236; k=0
  i=1; case "$(date +%H)" in "$(word 2 "$HH")") i=2;; "$(word 3 "$HH")") i=3;; esac      # an hour that has passed since it was fetched
  while [ $k -lt 6 ]; do
    h=$(word $i "$HH"); [ -n "$h" ] || break
    x=$(( 16 + k * cw )); hl=$(hlabel "$h"); [ "$h" = "$(date +%H)" ] && hl=Now
    mid REG 60 674 "$x" "$cw" "$hl"
    c=$(word $i "$HC"); n=$(word $((i + 1)) "$HC"); case $n in ''|-) ;; *) case $c in ''|-) c=$n;; *) [ "$n" -gt "$c" ] && c=$n;; esac;; esac
    ic=$(icon "$c" "${h}00"); [ -n "$ic" ] && img "$DIR/fonts/weather-small/$ic.png" $(( x + (cw - 120) / 2 )) 708
    p=$(word $i "$HP"); n=$(word $((i + 1)) "$HP"); case $p in ''|-) p=0;; esac; case $n in ''|-) n=0;; esac; [ "$n" -gt "$p" ] && p=$n
    t="$(minus "$(word $i "$HT")")°"; q=70; r=50; a=$(textw MED $q "$t"); b=$(textw REG $r "$p%")
    [ $(( a + b + 54 )) -gt 224 ] && { q=52; r=38; a=$(textw MED $q "$t"); b=$(textw REG $r "$p%"); }      # "−10°" and "100%"
    l=$(( x + (cw - a - b - 54) / 2 ))
    mid MED $q 878 "$l" 200 "$t" l; img "$DIR/fonts/drop.png" $(( l + a + 10 )) 851; mid REG $r 878 $(( l + a + 54 )) 150 "$p%" l
    i=$((i + 2)); k=$((k + 1))
  done
  panel 936 6 1436 130; i=0
  for s in "Humidity|${HU}%" "Wind|${WS} km/h" "Sunrise|$(hm "$SR")" "Sunset|$(hm "$SS")"; do
    x=$(( 10 + i * 357 )); mid REG 54 970 "$x" 357 "${s%%|*}"; mid SEMI 70 1028 "$x" 340 "${s#*|}"; i=$((i + 1))
  done
  OVER=""
}

aqi_advice() { # what the category means for health (India CPCB / US EPA wording, shortened)
  case "$1" in
    Good) echo "Air is clean. Minimal impact on health.";;
    Satisfactory) echo "Minor breathing discomfort for sensitive people.";;
    Moderate) if [ "$AQI_SCALE" = india ]; then echo "Breathing discomfort for people with lung or heart disease, children and older adults."
              else echo "Acceptable; a few very sensitive people may be affected."; fi;;
    Poor) echo "Breathing discomfort for most people on long exposure.";;
    "Very Poor") echo "Breathing illness on long exposure. Limit time outdoors.";;
    Severe) echo "Affects healthy people too. Stay indoors if you can.";;
    "Unhealthy for some") echo "People with lung or heart disease, children and older adults should limit time outdoors.";;
    Unhealthy) echo "Everyone may feel effects. Limit long or hard exertion outdoors.";;
    "Very Unhealthy") echo "Health alert: everyone should avoid long time outdoors.";;
    Hazardous) echo "Emergency conditions. Stay indoors.";;
  esac
}
view_aqi() {
  view_title "Air quality"
  load_weather
  [ -n "$AQI" ] || { nodata "Air quality needs Wi-Fi"; return; }
  txt "$MED" 190 120 "$VW_M" 0 l "AQI $AQI"
  txt "$SEMI" 76 300 "$VW_M" 0 l "$AQICAT"
  y=388
  wrap REG 46 780 "$(aqi_advice "$AQICAT")" | head -3 | while IFS= read -r l; do
    txt "$REG" 46 "$y" "$VW_M" 0 l "$l"; y=$(( y + 56 ))
  done
  # the two pollutants (24-hour averages); with the Indian scale, each one's own index
  x=900; y=146
  for p in "PM2.5|$PM25|$SI25" "PM10|$PM10|$SI10"; do
    n=${p%%|*}; r=${p#*|}; v=${r%%|*}; si=${r#*|}; [ -n "$v" ] || continue
    txt "$SEMI" 46 "$y" "$x" 0 l "$n  ·  24 h average"
    txt "$MED" 76 $(( y + 56 )) "$x" 0 l "$v µg/m³"
    if [ "$AQI_SCALE" = india ] && [ -n "$si" ]; then
      ex=""; [ "$si" -ge "$AQI" ] && ex="  ·  sets the AQI"
      txt "$REG" 44 $(( y + 152 )) "$x" 0 l "index $si$ex"
    fi
    y=$(( y + 222 ))
  done
  box 600 "$VW_M" $(( W - 2 * VW_M )) 2 BLACK
  # PM2.5 hour by hour, with the 24-hour safe limit as a dashed line
  lim=60; [ "$AQI_SCALE" = india ] || lim=35
  txt "$SEMI" 46 618 "$VW_M" 0 l "PM2.5, last 24 hours"
  rtxt "$REG" REG 42 622 $(( W - VW_M )) "dashed line: safe limit $lim"
  n=$(echo $AP | wc -w); [ "$n" -gt 0 ] || return
  mx=$lim; for v in $AP; do [ "$v" != - ] && [ "$v" -gt "$mx" ] && mx=$v; done
  mx=$(( mx * 112 / 100 ))
  base=976; ch=270; sw=$(( (W - 2 * VW_M) / n )); bw=$(( sw * 62 / 100 ))
  i=1
  for v in $AP; do
    x=$(( VW_M + (i - 1) * sw ))
    if [ "$v" != - ]; then
      bh=$(( v * ch / mx )); [ $bh -lt 3 ] && bh=3
      box $(( base - bh )) $(( x + (sw - bw) / 2 )) "$bw" "$bh" BLACK
    fi
    h=$(word $i "$AH")
    [ $(( (n - i) % 6 )) -eq 0 ] && txt "$REG" 40 990 $(( x - 60 )) $(( W - x - sw > 60 ? W - x - sw - 60 : 0 )) c "$( [ $i = "$n" ] && echo Now || hlabel "$h")"
    i=$((i + 1))
  done
  ly=$(( base - lim * ch / mx )); x=$VW_M
  while [ $x -lt $(( W - VW_M )) ]; do box "$ly" "$x" 14 3 BLACK; x=$(( x + 28 )); done
  box "$base" "$VW_M" $(( W - 2 * VW_M )) 2 BLACK
}

hol_icon() { # hol_icon NAME -> its symbol in fonts/holidays/
  case "$1" in
    *Republic*) echo flag;; *Independence*) echo kite;; *Fitr*) echo eid;; *Holi) echo holi;; *"Good Friday"*|*Easter*) echo cross;;
    *"Ram Navami"*) echo bow;; *Mahavir*) echo hand;; *Bakrid*|*Adha*|*Zuha*) echo goat;; *Buddha*) echo lotus;; *Muharram*) echo moon;;
    *Milad*) echo mosque;; *Janmashtami*) echo flute;; *Gandhi*) echo glasses;; *Dussehra*) echo fire;; *Diwali*) echo lamp;;
    *"Guru "*) echo khanda;; *Christmas*) echo tree;; *) echo palm;;
  esac
}
view_holidays() { # the next one on top, the following six below
  Y=$(date +%Y); M=$(num "$(date +%m)"); D=$(num "$(date +%d)")
  k=$(printf '%04d-%02d-%02d' "$Y" "$M" "$D"); OVER=-O
  i=0
  grep '^[0-9]' "$HOLFILE" | sort | awk -v k="$k" '$1 >= k' | head -7 > /tmp/tableclock.hols
  while IFS= read -r line; do
    hd=${line%% *}; name=${line#* }
    hy=${hd%%-*}; hmo=${hd#*-}; hmo=$(num "${hmo%-*}"); hdd=$(num "${hd##*-}")
    in=$(( $(jdn "$hy" "$hmo" "$hdd") - $(jdn "$Y" "$M" "$D") )); u=days; [ $in = 1 ] && u=day
    wd=$(echo "Sunday Monday Tuesday Wednesday Thursday Friday Saturday" | cut -d' ' -f$(( $(dow "$hy" "$hmo" "$hdd") + 1 )))
    if [ $i = 0 ]; then
      panel 6 6 1436 330; img "$DIR/fonts/holidays/large/$(hol_icon "$name").png" 46 56
      mid SEMI 164 110 316 830 "$name" l; mid REG 92 240 316 830 "$wd, $hdd $(echo "$MONTHS" | cut -d' ' -f"$hmo")" l
      if [ $in = 0 ]; then mid SEMI 110 171 1166 256 Today; else mid MED 214 136 1166 256 "$in"; mid REG 82 264 1166 256 $u; fi
    else
      x=$(( 6 + (i - 1) % 2 * 723 )); y=$(( 348 + (i - 1) / 2 * 242 )); panel "$y" "$x" 713 232
      img "$DIR/fonts/holidays/$(hol_icon "$name").png" $(( x + 24 )) $(( y + 64 ))
      mid SEMI 88 $(( y + 76 )) $(( x + 150 )) 366 "$name" l; mid REG 70 $(( y + 164 )) $(( x + 150 )) 366 "$(echo "$wd" | cut -c1-3) $hdd $(echo "$MONS" | cut -d' ' -f"$hmo")" l
      if [ $in = 0 ]; then mid SEMI 70 $(( y + 116 )) $(( x + 536 )) 164 Today; else mid MED 116 $(( y + 84 )) $(( x + 536 )) 164 "$in"; mid REG 58 $(( y + 176 )) $(( x + 536 )) 164 $u; fi
    fi
    i=$((i + 1))
  done < /tmp/tableclock.hols
  rm -f /tmp/tableclock.hols; OVER=""
  [ $i -gt 0 ] || { view_title "Upcoming holidays"; nodata "Holiday list needs updating"; }
}

view_calendar() { # a month: this one, or the one in CALMONTH; uses cd_geom's variables of the grid
  Y=$(date +%Y); M=$(num "$(date +%m)"); D=$(num "$(date +%d)"); cal_month
  [ "$CALY$CALM" = "$Y$M" ] || D=0
  button 6 6 230 120 96 "←"; button 6 246 956 120 96 "$(echo "$MONTHS" | cut -d' ' -f"$CALM") $CALY" on; button 6 1212 230 120 96 "→"
  PCOLS=7; PCELL=206; PW=200; PCX=6; PTOP=206; PFIRST=$(slot1 "$CALY" "$CALM"); PLAST=$(mdays "$CALY" "$CALM")
  PROWS=$(( (PFIRST + PLAST + 6) / 7 )); PRH=$(( 868 / PROWS )); h=$(( PRH - 8 )); OVER=-O
  [ "$WEEK_START" = mon ] && days="Mon Tue Wed Thu Fri Sat Sun" || days="Sun Mon Tue Wed Thu Fri Sat"
  i=0; for d in $days; do mid SEMI 60 170 $(( PCX + i * PCELL )) "$PW" "$d"; i=$((i + 1)); done
  img "$DIR/fonts/grids/calendar7x$PROWS.png" "$PCX" "$PTOP"
  cd_blank 0 "$PFIRST"; cd_blank $(( PFIRST + PLAST )) $(( 7 * PROWS ))
  hols=$(grep "^$(printf '%04d-%02d-' "$CALY" "$CALM")" "$HOLFILE" 2>/dev/null)
  d=1
  while [ $d -le "$PLAST" ]; do
    i=$(( PFIRST + d - 1 )); x=$(( PCX + i % 7 * PCELL )); y=$(( PTOP + i / 7 * PRH )); r=$(( W - x - PW )); on=""
    [ $d = "$D" ] && { on=white; img "$DIR/fonts/buttons/${PW}x$h.png" "$x" "$y"; }      # today: white on black
    hn=""; case "$hols" in *-"$(printf '%02d' $d) "*) hn=$(echo "$hols" | sed -n "s/^[0-9]*-[0-9]*-$(printf '%02d' $d) //p" | head -1);; esac
    if [ -n "$hn" ]; then          # a holiday: its name below the day, on one or two lines
      _p=$(( h * 46 / 100 )); txt "$SEMI" $_p $(( y + h * 23 / 100 - _p * 516 / 1000 )) "$x" "$r" c "$d" $on
      wraps REG $(( h * 27 / 100 )) 192 2 "$hn" > /tmp/tableclock.hol; n=$(wc -l < /tmp/tableclock.hol); ly=$(( y + h * (n > 1 ? 55 : 68) / 100 ))
      while IFS= read -r l; do
        _p=$(fitpx REG $(( h * 27 / 100 )) 188 "$l"); txt "$REG" "$_p" $(( ly - _p * 516 / 1000 )) "$x" "$r" c "$l" $on; ly=$(( ly + h * 25 / 100 ))
      done < /tmp/tableclock.hol
    else txt "$MED" 90 $(( y + h / 2 - 46 )) "$x" "$r" c "$d" $on; fi
    d=$((d + 1))
  done
  rm -f /tmp/tableclock.hol; OVER=""
}
cal_month() { # sets CALY CALM, the month the calendar shows
  read -r CALY CALM 2>/dev/null < "$CALMONTH" || { CALY=$(date +%Y); CALM=$(num "$(date +%m)"); }
}
cal_tap() { # cal_tap X Y: the arrows go to the month before or after (prints calendar), the rest back to the clock
  [ "$2" -lt 136 ] && { [ "$1" -lt 241 ] || [ "$1" -ge 1207 ]; } || { echo main; return; }
  cal_month; if [ "$1" -lt 241 ]; then CALM=$(( CALM - 1 )); else CALM=$(( CALM + 1 )); fi
  [ $CALM = 0 ] && { CALM=12; CALY=$(( CALY - 1 )); }; [ $CALM = 13 ] && { CALM=1; CALY=$(( CALY + 1 )); }
  echo "$CALY $CALM" > "$CALMONTH"; echo calendar
}

matches_changed() { # is what draw_matches last showed out of date? (a new score, or a match started or ended)
  [ "$MATCHES" != off ] && { [ "$MATCHFILE" -nt "$MDRAWN" ] || [ "$CRICKFILE" -nt "$MDRAWN" ] || [ "$(next_matches 2)" != "$MSHOWN" ]; }
}
view_matches() { # the next 8 matches, each in its own frame; a tap on one opens its page
  [ -n "$LISTREADY" ] || list_seen matches; echo "$LISTSHOWN" > /tmp/tableclock.next
  if [ -z "$LISTSHOWN" ]; then
    [ -f "$MATCHFILE" ] && nodata "No matches scheduled" || nodata "Matches need Wi-Fi"; return; fi
  i=0; OVER=-O
  while IFS='|' read -r who day at sh _ _ l hi ai _; do
    x=$(( 6 + i % 2 * 723 )); y=$(( 6 + i / 2 * 267 )); panel "$y" "$x" 713 257; i=$((i + 1))
    case "$l$day" in cricketLive|cricketNow|cricketOver)      # the flag, the score of the team that bats, and how it stands
      z=0; [ -f "$LOGOS/teams/120/$hi.png" ] && { z=150; img "$LOGOS/teams/120/$hi.png" $(( x + 26 )) $(( y + 18 )); }
      mid SEMI 96 $(( y + 78 )) $(( x + 26 + z )) $(( 661 - z )) "$who" l
      mid REG 62 $(( y + 196 )) $(( x + 26 )) 661 "$day${at:+  ·  $at}${sh:+  ·  $sh}" l; continue;;
    esac
    case "$who" in
      *" v "*) hn=${who%% v *}; an=${who#* v }; b=${at%%  ·*}; t=$day; [ -n "$sh" ] && { b="$sh min"; t="Starts in"; };;
      *) b=$(echo "$who" | sed 's/.* \([0-9]* - [0-9]*\) .*/\1/'); hn=${who%% "$b"*}; an=${who#*"$b" }
        t=$at; [ "$day" = Live ] || [ "$at" = "Full time" ] || t="$day, $at";;
    esac
    case $b in "time to be"*) b="time TBC";; started*) b=Now; t=$at;; esac
    c=713; if has_crests 120; then c=377; img "$LOGOS/teams/120/$hi.png" $(( x + 36 )) $(( y + 18 )); img "$LOGOS/teams/120/$ai.png" $(( x + 557 )) $(( y + 18 )); fi
    k=$(( x + (713 - c) / 2 + 10 )); c=$(( c - 20 )); u=$(( y + 60 )); v=$(( y + 138 )); [ "$t" = "Starts in" ] && { u=$(( y + 124 )); v=$(( y + 44 )); }
    case "$b" in [0-9]*" - "*) mid SEMI 120 "$u" "$k" $c "$b";; *) mid SEMI 100 "$u" "$k" $c "$b";; esac
    z=0; o=24; m=$LOGOS/$l-tiny.png; case "$MATCHES" in *" "*) [ -f "$m" ] && z=60;; esac
    [ "$day" = Live ] && { z=$(( LIVEW + 16 )); o=22; m=$DIR/fonts/live.png; }        # instead of the league's symbol
    p=$(fitpx REG 62 $(( c - z )) "$t"); k=$(( k + (c - z - $(textw REG "$p" "$t")) / 2 ))
    [ $z -gt 0 ] && img "$m" "$k" $(( v - o ))
    txt "$REG" "$p" $(( v - p * 516 / 1000 )) $(( k + z )) 0 l "$t"
    mid SEMI 66 $(( y + 210 )) $(( x + 30 )) 316 "$hn" l
    p=$(fitpx SEMI 66 316 "$(plain "$an")"); mid SEMI "$p" $(( y + 210 )) $(( x + 683 - $(textw SEMI "$p" "$(plain "$an")") )) 340 "$an" l
  done < /tmp/tableclock.next
  rm -f /tmp/tableclock.next; OVER=""
}
list_now() { # list_now matches|league:LEAGUE: what such a page lists now
  case $1 in matches) next_matches 8;; *) next_matches 5 "${1#*:}"; cat "$TABLES-${1#*:}" 2>/dev/null | cksum;; esac
}
list_seen() { # list_seen matches|league:LEAGUE: sets LISTSHOWN, and for a tap the matches in LISTED
  LISTSHOWN=$(list_now "$1"); [ "$1" != matches ] || echo "$LISTSHOWN" | cut -d'|' -f10 > "$LISTED"
}
list_again() { # once a minute, and when scores arrive: draw such a page again if it has changed; it stays while a match is on
  [ "$1" = "$LISTMIN" ] && ! [ "$MATCHFILE" -nt "$LISTAT" ] && ! [ "$CRICKFILE" -nt "$LISTAT" ] && return
  LISTMIN=$1; touch "$LISTAT"
  if [ "$(list_now "$VIEW")" != "$LISTSHOWN" ]; then
    open_page "$VIEW"; LISTS=$(( ${LISTS:-0} + 1 )); if [ $(( LISTS % 10 )) = 0 ]; then refresh flash; else refresh; fi
  fi
  case "$LISTSHOWN" in *"|Live|"*) VIEWAT=$(date +%s);; esac
}

# A league: its whole table, in two columns or for more than 20 teams (Champions League) in three, and the next 5 matches.
league_name() {
  case "$1" in eng.1) echo "Premier League";; uefa.champions) echo "Champions League";; fifa.world) echo "World Cup";;
    esp.1) echo "La Liga";; ita.1) echo "Serie A";; ger.1) echo "Bundesliga";; ind.1) echo "Indian Super League";; *) echo "Matches";; esac
}
view_league() { # view_league LEAGUE: its whole table, and below it the next five matches
  _r=$LISTREADY; open_page "table:$1"; LISTREADY=$_r      # the table takes long to draw: a picture if there is one
  [ -n "$LISTREADY" ] || list_seen "league:$1"; echo "$LISTSHOWN" | grep '|' > /tmp/tableclock.next
  cw=287; x=6; OVER=-O
  while IFS='|' read -r who day at _ _ _ l hi ai _; do
    [ $x -gt 6 ] && box 866 $(( x - 1 )) 3 176 BLACK
    [ "$at" = "time to be confirmed" ] && at="time TBC"
    v=v; case "$who" in *" v "*) ;; *) v=$(echo "$who" | sed 's/.* \([0-9]* - [0-9]*\) .*/\1/');; esac
    m=$(( x + cw / 2 )); z=92; g=26; [ "$v" = v ] || { z=72; g=58; }
    if has_crests $z; then
      img "$LOGOS/teams/$z/$hi.png" $(( m - g - z )) $(( 904 - z / 2 )); img "$LOGOS/teams/$z/$ai.png" $(( m + g )) $(( 904 - z / 2 ))
      if [ "$v" = v ]; then mid REG 54 904 $(( m - g )) $(( 2 * g )) v; else mid SEMI 54 904 $(( m - g + 4 )) $(( 2 * g - 8 )) "$v"; fi
    else mid MED 54 904 $(( x + 14 )) $(( cw - 28 )) "$who"; fi
    if [ "$day" = Live ]; then img "$DIR/fonts/live.png" $(( m - LIVEW / 2 )) 955; else mid REG 50 977 $(( x + 14 )) $(( cw - 28 )) "$day"; fi; mid SEMI 60 1028 $(( x + 14 )) $(( cw - 28 )) "$at"
    x=$(( x + cw ))
  done < /tmp/tableclock.next
  [ $x -gt 6 ] || mid MED 60 954 40 1368 "No matches scheduled"
  rm -f /tmp/tableclock.next; OVER=""
}
view_table() { # view_table LEAGUE: what of that page stays the same between two matches
  t=$TABLES-$1; n=$(cat "$t" 2>/dev/null | wc -l); cols=2; w=713; px=62; z=60; cz=60; OVER=-O
  if [ "$n" -gt 20 ]; then cols=3; w=472; px=46; z=46; cz=40; fi
  panel 842 6 1436 224
  if [ "$n" -eq 0 ]; then panel 6 6 1436 824; mid MED 64 418 40 1368 "The table needs Wi-Fi"
  else
    c=0; while [ $c -lt $cols ]; do panel 6 $(( 6 + c * (w + 10) )) "$w" 824; c=$((c + 1)); done
    draw_table "$t" $cols "$w" $px $z $cz
  fi
  hx=34; [ -f "$LOGOS/$1-tiny.png" ] && { img "$LOGOS/$1-tiny.png" 32 14; hx=90; }
  mid SEMI $(( px * 3 / 4 )) 38 $hx $(( w - (cols == 2 ? 290 : 180) - hx )) "$(league_name "$1")" l
  OVER=""
}
# draw_table FILE COLUMNS WIDTH PX BADGE CREST: one awk works out all places, which is much
# faster than measuring each text in the shell. Each column has its own frame. The badge behind a place:
# black = as good as the first place, a line = the other good ones (Europa League), grey = relegated or out.
draw_table() {
  { plain "$(cut -d'|' -f3 "$1")"; echo "=="; cat "$1"; } |
  awk -F'|' -v teams="$(wc -l < "$1")" -v cols="$2" -v w="$3" -v px="$4" -v z="$5" -v cz="$6" -v mw="$MED_W" -v rw="$REG_W" -v sw="$SEMI_W" '
    function tw(s, f, p,  i, j, v) { v = 0
      if (substr(s, 1, 1) == "-") s = "+" substr(s, 2)      # drawn as a real minus sign, as wide as a plus
      for (i = 1; i <= length(s); i++) if ((j = index(A, substr(s, i, 1))) > 0) v += F[f, j]
      return int(v * p / 1000 + 0.5) }
    function text(f, p, cy, x, s, white) { printf "T|%s|%d|%d|%d|%s|%s\n", f, p, cy - int(p * 0.516), x, s, white }
    function right(f, p, cy, x, s) { text(f, p, cy, x - tw(s, f, p), s) }
    function wider(k, s, f, p,  v) { v = tw(s, f, p); if (v > C[k]) C[k] = v }
    BEGIN { A = " !\"#$%&\047()*+,-./0123456789:;<=>?@ABCDEFGHIJKLMNOPQRSTUVWXYZ[\\]^_`abcdefghijklmnopqrstuvwxyz{|}~"
      n = split(mw, a, " "); for (i = 1; i <= n; i++) F["M", i] = a[i]
      n = split(rw, a, " "); for (i = 1; i <= n; i++) F["R", i] = a[i]
      n = split(sw, a, " "); for (i = 1; i <= n; i++) F["S", i] = a[i] }
    $0 == "==" { names = NR; next }
    !names { N[NR] = $0; next }
    { L[++m] = $0; wider("pts", $6, "S", px + 6); wider("gd", $5, "R", px); wider("p", $4, "R", px) }
    END { hp = int(px * 0.72); wider("pts", "Pts", "R", hp); wider("gd", "GD", "R", hp); wider("p", "P", "R", hp)
      per = int((m + cols - 1) / cols); rh = int(760 / (per < 9 ? 9 : per)); split(L[1], a, "|"); best = a[7]
      for (k = 0; k < m; k++) { split(L[k + 1], a, "|"); c = int(k / per); x = 6 + c * (w + 10); cy = 62 + int(rh * (k % per + 0.5))
        r1 = x + w - 28; r2 = r1 - C["pts"] - int(px * 0.34); r3 = (cols == 2) ? r2 - C["gd"] - int(px * 0.34) : r2      # no room for the goals in three columns
        if (k % per == 0) { right("R", hp, 38, r1, "Pts"); if (cols == 2) right("R", hp, 38, r2, "GD"); right("R", hp, 38, r3, "P") }
        b = (a[7] == "") ? "" : (a[7] == best) ? "black" : (a[7] ~ /[Rr]elegat|[Ee]liminat/) ? "grey" : "line"
        if (b != "") printf "G|%s%d|%d|%d\n", b, z, x + 22, cy - int(z / 2)
        p = int(px * 0.9); f = (b == "") ? "M" : "S"; text(f, p, cy, x + 22 + int((z - tw(a[1], f, p)) / 2), a[1], b == "black" ? "white" : "")
        xc = x + 22 + z + int(px / 3); printf "I|%s|%d|%d\n", a[2], xc, cy - int(cz / 2)
        xn = xc + cz + int(px * 0.3); room = r3 - C["p"] - 12 - xn; p = px; while (p > 20 && tw(N[k + 1], "M", p) > room) p--
        text("M", p, cy, xn, a[3]); right("R", px, cy, r3, a[4]); if (cols == 2) right("R", px, cy, r2, a[5]); right("S", px + 6, cy, r1, a[6]) } }' |
  while IFS='|' read -r k a b c d e f; do
    case $k in
      T) case $a in M) a=$MED;; S) a=$SEMI;; *) a=$REG;; esac; txt "$a" "$b" "$c" "$d" 0 l "$e" "$f";;
      I) [ -f "$LOGOS/teams/$6/$a.png" ] && img "$LOGOS/teams/$6/$a.png" "$b" "$c";;
      G) img "$DIR/fonts/badges/$a.png" "$b" "$c";;
    esac
  done
}

# One match. Before it: how the teams are doing and their last meetings. From the start on:
# the score, a timeline with the goals and red cards, and four statistics, fetched again every
# minute while it is being played.
view_match() { # view_match MATCH-ID
  pg=$MPAGE-$1; MPT=""; [ -f "$pg" ] && read -r MPT < "$pg"
  c=$(crick_line "$1"); [ -n "$c" ] && { view_cricket "$1" "$c"; return; }
  t=$(next_matches 1 "$1")   # not inside the next line: some shells would run it with that IFS
  IFS='|' read -r who day at LEFT _ _ l hi ai _ <<EOF
$t
EOF
  [ -n "$who" ] || { nodata "This match is over"; return; }
  IFS='|' read -r _ hn an _ _ hs as c _ <<EOF
$(awk -F'|' -v e="$1" '$16 == e' "$MATCHFILE")
EOF
  # The page can be newer than the list of matches, or older.
  st=""; x=$(grep '^H|' "$pg" 2>/dev/null); _at=0; { read -r _at _ < "$pg.at"; } 2>/dev/null; _ok=$(cat "$MATCHES_OK" 2>/dev/null)
  [ "${_at:-0}" -ge "${_ok:-0}" ] || { [ "$day" = Live ] && x=""; }
  case $x in "H|in|"*|"H|post|"*) IFS='|' read -r _ st hs as c <<EOF
$x
EOF
  ;; esac
  [ -n "$st$hs" ] && { view_played "$l"; return; }
  view_preview "$l"
}
match_teams() { # the top of the page of a match: crests and names; the middle is for the score or the time
  panel 6 6 1436 324
  [ -f "$LOGOS/teams/170/$hi.png" ] && [ -f "$LOGOS/teams/170/$ai.png" ] && g=170 || g=""
  [ -n "$g" ] && { img "$LOGOS/teams/170/$hi.png" 155 24; img "$LOGOS/teams/170/$ai.png" 1123 24; }
  for x in "20 968 $hn" "988 20 $an"; do
    _l=${x%% *}; x=${x#* }; r=${x%% *}; x=${x#* }
    p=$(fitpx SEMI 72 440 "$(plain "$x")"); txt "$SEMI" "$p" $(( (${g:-0} > 0 ? 254 : 168) - p * 516 / 1000 )) "$_l" "$r" c "$x"
  done
}
match_when() { # when it starts, in the middle of the top; uses day, at and LEFT
  case $at in time*|started*|yet*) b=$day; t=$at;; *) b=$at; t=$day;; esac
  [ -n "$LEFT" ] && { b="$LEFT min"; t="Starts in"; }
  OVER=-O
  if [ -n "$LEFT" ]; then txt "$REG" 62 32 0 0 c "$t"; p=$(fitpx SEMI 180 500 "$b"); txt "$SEMI" "$p" $(( 190 - p * 516 / 1000 )) 0 0 c "$b"
  else
    p=$(fitpx SEMI 180 500 "$b"); txt "$SEMI" "$p" $(( 116 - p * 516 / 1000 )) 0 0 c "$b"
    p=$(fitpx REG 72 500 "$t"); txt "$REG" "$p" $(( 254 - p * 516 / 1000 )) 0 0 c "$t"
  fi
  OVER=""
}
table_button() { # table_button LEAGUE: the buttons at the bottom of the page of a match (see on_tap); only the second without a league
  _x=6; for _t in ${1:+"League table"} "All matches"; do
    img "$DIR/fonts/frames/330x60.png" $_x 1004; txt "$SEMI" 46 1010 $_x $(( W - _x - 330 )) c "$_t"; _x=346; done
}
view_preview() { # view_preview LEAGUE: before a match, when it is, how the teams are doing, and their last meetings; uses the variables of view_match
  match_teams; panel 340 6 1436 320; panel 670 6 1436 324; table_button "$1"
  match_when
  [ -f "$pg" ] || { txt "$REG" 54 472 0 0 c "Loading..."; return; }
  v=$(sed -n 's/^V|//p' "$pg"); [ -n "$v" ] && { p=$(fitpx REG 52 726 "$(plain "$v")"); txt "$REG" "$p" $(( 1034 - p * 516 / 1000 )) $(( 1424 - $(textw REG "$p" "$(plain "$v")") )) 0 l "$v"; }
  # both teams: this season, and the last five results, the latest on the right
  t=$({ awk -F'|' -v h="$hi" -v a="$ai" 'function nth(n) { return n ((n % 100 > 10 && n % 100 < 14) ? "th" : n % 10 == 1 ? "st" : n % 10 == 2 ? "nd" : n % 10 == 3 ? "rd" : "th") }
      $2 == h { p = $1; q = $6; g = $5 } $2 == a { P = $1; Q = $6; G = $5 }
      END { if (p && P) { print "S|Place|" nth(p) "|" nth(P); print "S|Points|" q "|" Q; print "S|Goal diff.|" g "|" G } }' "$TABLES-$1" 2>/dev/null
    grep '^S|' "$pg"; })
  f=$(grep '^F|' "$pg"); n=$(echo "$t" | grep -c '^S'); fw=0; [ -n "$f" ] && fw=320
  if [ "$n" -eq 0 ] && [ -z "$f" ]; then txt "$REG" 54 472 0 0 c "No results this season yet"
  else
    for x in "420 $hi $hn" "546 $ai $an"; do
      y=${x%% *}; x=${x#* }; a=${x%% *}; x=${x#* }
      if [ -f "$LOGOS/teams/92/$a.png" ]; then img "$LOGOS/teams/92/$a.png" 24 "$y"
      else p=$(fitpx MED 50 116 "$(plain "$x")"); txt "$MED" "$p" $(( y + 46 - p * 516 / 1000 )) 20 0 l "$x"; fi
    done
    box 528 24 1400 2 BLACK; i=0
    [ "$n" -gt 0 ] && echo "$t" | while IFS='|' read -r _ lb a b; do
      x=$(( 126 + (1300 - fw) * i / n )); r=$(( W - 126 - (1300 - fw) * (i + 1) / n )); i=$((i + 1))
      txt "$REG" 48 354 "$x" "$r" c "$lb"; txt "$SEMI" 86 422 "$x" "$r" c "$a"; txt "$SEMI" 86 548 "$x" "$r" c "$b"
    done
    if [ -n "$f" ]; then
      txt "$REG" 48 354 1106 22 c "Last five"; f=${f#F|}
      for x in "${f%|*} 438" "${f#*|} 564"; do
        y=${x#* }; x=${x% *}; l=$(( 1426 - 64 * ${#x} ))
        while [ -n "$x" ]; do r=${x#?}; a=${x%"$r"}; x=$r; case $a in W|D|L) img "$DIR/fonts/match/$a.png" "$l" "$y";; esac; l=$(( l + 64 )); done
      done
    fi
  fi
  # the last meetings, the latest first: crests (or names) over the score
  n=$(grep -c '^M|' "$pg"); i=0
  [ "$n" -gt 0 ] || { txt "$REG" 54 804 0 0 c "No earlier meetings"; return; }
  txt "$REG" 48 684 0 0 c "Last meetings"
  grep '^M|' "$pg" | while IFS='|' read -r _ e a hs as b; do
    x=$(( 6 + 1436 * i / n + 1436 / n / 2 )); i=$((i + 1))
    if [ -f "$LOGOS/teams/72/$a.png" ] && [ -f "$LOGOS/teams/72/$b.png" ]; then img "$LOGOS/teams/72/$a.png" $(( x - 104 )) 744; img "$LOGOS/teams/72/$b.png" $(( x + 32 )) 744
    else
      [ "$a" = "$hi" ] && { a=$hn; b=$an; } || { a=$an; b=$hn; }
      for y in "$(( x - 68 )) $a" "$(( x + 68 )) $b"; do a=${y#* }; p=$(fitpx MED 44 128 "$(plain "$a")"); txt "$MED" "$p" $(( 780 - p * 516 / 1000 )) $(( ${y%% *} - $(textw MED "$p" "$(plain "$a")") / 2 )) 0 l "$a"; done
    fi
    txt "$SEMI" 88 826 $(( x - 68 - $(textw SEMI 88 "$hs") / 2 )) 0 l "$hs"; txt "$SEMI" 88 826 $(( x + 68 - $(textw SEMI 88 "$as") / 2 )) 0 l "$as"
    box 868 $(( x - 14 )) 28 7 BLACK
    set -- $(local_time "$e"); t="$3 $(echo "$MONS" | cut -d' ' -f"$2") $1"; txt "$REG" 46 926 $(( x - $(textw REG 46 "$t") / 2 )) 0 l "$t"
    [ $i -lt "$n" ] && box 744 $(( 6 + 1436 * i / n - 1 )) 2 226 BLACK
  done
}
view_played() { # view_played LEAGUE: a match that has begun or is over; uses the variables of view_match
  match_teams; panel 340 6 1436 320; panel 670 6 1436 324; table_button "$1"
  OVER=-O; t="$hs - $as"; txt "$SEMI" "$(fitpx SEMI 216 500 "$t")" 3 0 0 c "$t"; OVER=""
  [ -z "$st" ] && [ "$at" = "Full time" ] && st=post      # the page is not here yet: what the list says
  if [ "$st" = post ]; then txt "$MED" 62 222 0 0 c "Full time"
  elif [ -z "$st" ] && [ "$day" = Now ]; then txt "$REG" 62 222 0 0 c "$at"
  else
    [ "$c" = HT ] && at="Half time" || at=$c
    x=$(( (W - LIVEW - 16 - $(textw REG 62 "$at")) / 2 ))
    img "$DIR/fonts/live.png" "$x" 231; txt "$REG" 62 222 $(( x + LIVEW + 16 )) 0 l "$at"
  fi
  # the timeline: home above the line, away below
  g=24; for x in "$hi 366" "$ai 542"; do [ -f "$LOGOS/teams/92/${x% *}.png" ] && img "$LOGOS/teams/92/${x% *}.png" $g "${x#* }"; done
  [ "$st" = post ] && c=FT
  timeline "$c" | while IFS='|' read -r k a b x t; do
    case $k in
      I) img "$DIR/fonts/match/$a.png" "$b" "$x";;
      B) box 491 "$a" "$b" 18 BLACK;;
      T) txt "$MED" "$a" "$b" "$x" 0 l "$t";;
    esac
  done
  # the statistics that have something to tell
  t=$(awk -F'|' '$1 == "H" { on = ($2 != "pre") } on && $1 == "S" && $3 + $4 > 0' "$pg" 2>/dev/null)
  n=$(echo "$t" | grep -c '^S'); i=0
  if [ "$n" -eq 0 ]; then
    [ "$st" = post ] && t="No statistics for this match" || t="Statistics appear as the match goes on"
    [ -f "$pg" ] || t="Loading..."
    txt "$REG" 54 804 0 0 c "$t"
  else
    echo "$t" | while IFS='|' read -r _ lb a b; do
      x=$(( 6 + 1436 * i / n )); r=$(( W - 6 - 1436 * (i + 1) / n )); t="$a – $b"
      p=$(fitpx SEMI 108 $(( 1436 / n - 40 )) "$a - $b")
      txt "$REG" 60 735 "$x" "$r" c "$lb"; txt "$SEMI" "$p" $(( 878 - p * 516 / 1000 )) "$x" "$r" c "$t"
      [ $i -gt 0 ] && box 700 $(( x - 1 )) 3 264 BLACK
      i=$((i + 1))
    done
  fi
}
# What to draw on the timeline: I|image|x|y, B|x|width (the minutes played) and T|px|top|x|text.
# The names are as large as they fit beside each other: in one row, in two, then smaller, then only the minutes.
cricket_meetings() { # the last meetings, as in view_preview, with a row for each team
  n=$(grep -c '^M|' "$pg"); i=0
  [ "$n" -gt 0 ] || { txt "$REG" 54 804 0 0 c "No earlier meetings"; return; }
  txt "$REG" 48 684 0 0 c "Last meetings"
  grep '^M|' "$pg" | while IFS='|' read -r _ e a hs as b; do
    l=$(( 6 + 1436 * i / n )); i=$((i + 1)); cw=$(( 1436 / n )); [ $cw -gt 360 ] && { l=$(( l + (cw - 360) / 2 )); cw=360; }; r=$(( l + cw / 2 ))
    for x in "746 $a $hs" "834 $b $as"; do
      t=${x%% *}; x=${x#* }; f=${x%% *}; x=${x#* }; [ -n "$x" ] || x="–"
      if [ -f "$LOGOS/teams/72/$f.png" ]; then img "$LOGOS/teams/72/$f.png" $(( l + 20 )) "$t"; else [ "$f" = "$hi" ] && f=$hn || f=$an; txt "$MED" 40 $(( t + 15 )) $(( l + 16 )) 0 l "$(echo "$f" | cut -c1-3 | tr a-z A-Z)"; fi
      p=$(fitpx SEMI 74 $(( cw - 124 )) "$x"); txt "$SEMI" "$p" $(( t + 36 - p * 516 / 1000 )) $(( l + 106 )) 0 l "$x"
    done
    set -- $(local_time "$e"); t="$3 $(echo "$MONS" | cut -d' ' -f"$2") $1"; txt "$REG" 46 926 $(( r - $(textw REG 46 "$t") / 2 )) 0 l "$t"
    [ $i -lt "$n" ] && box 744 $(( 6 + 1436 * i / n - 1 )) 2 226 BLACK
  done
}
view_cricket() { # view_cricket MATCH-ID LINE: the page of a cricket match, before, during and after it
  IFS='|' read -r e hn an _ st hs as _ _ _ ti _ _ hi ai _ _ se _ <<EOF
$2
EOF
  IFS='|' read -r big ov ln _ sc ot runs o all tg <<EOF
$(echo "$2" | crick_text)
EOF
  match_teams; panel 340 6 1436 320; panel 670 6 1436 324
  table_button ""; x=$se; [ "$st" = pre ] || x="$ti  ·  $se"
  p=$(fitpx REG 52 1060 "$(plain "$x")"); rtxt "$REG" REG "$p" $(( 1034 - p * 516 / 1000 )) 1424 "$x"
  if [ "$st" = pre ]; then
    t=$(next_matches 1 "$1")      # not inside the next line, as in view_match
    IFS='|' read -r _ day at LEFT _ <<EOF
$t
EOF
    at=${at%%  ·*}; match_when
    [ -f "$pg" ] || { txt "$REG" 54 472 0 0 c "Loading..."; return; }
    v=$(sed -n 's/^V|//p' "$pg"); [ -n "$v" ] || v=$se
    txt "$SEMI" 110 386 0 0 c "$ti"; p=$(fitpx REG 80 1380 "$(plain "$v")"); txt "$REG" "$p" $(( 582 - p * 516 / 1000 )) 0 0 c "$v"
    cricket_meetings; return
  fi
  OVER=-O
  if [ "$st" = post ] || [ -z "$hs$as" ]; then
    case $big in *" won") t=${big% won}; big=Won; ln=${ln%% v *}; [ "$t" = "$hn" ] || [ "$t" = "$an" ] && big="$t won";; *" v "*) big=$ln; ln="";; esac
    p=$(fitpx SEMI 150 520 "$(plain "$big")"); txt "$SEMI" "$p" $(( (${#ln} > 0 ? 116 : 168) - p * 516 / 1000 )) 0 0 c "$big"
    [ -n "$ln" ] && { p=$(fitpx REG 72 520 "$(plain "$ln")"); txt "$REG" "$p" $(( 232 - p * 516 / 1000 )) 0 0 c "$ln"; }
  else
    p=$(fitpx SEMI 184 500 "$sc"); txt "$SEMI" "$p" $(( 96 - p * 516 / 1000 )) 0 0 c "$sc"
    t=${o:+$o overs}; x=$(echo "$2" | cut -d'|' -f8); case $x in Lunch|Tea|Dinner|Drinks|Stumps|Rain*|Bad*|Innings*) t=$x;; esac
    x=$(( (W - LIVEW - 16 - $(textw REG 62 "$t")) / 2 )); img "$DIR/fonts/live.png" "$x" 180; txt "$REG" 62 170 $(( x + LIVEW + 16 )) 0 l "$t"
    [ -n "$ot" ] && { p=$(fitpx MED 58 500 "$(plain "$ot")"); txt "$MED" "$p" $(( 282 - p * 516 / 1000 )) 0 0 c "$ot"; }
  fi
  OVER=""
  # who bats and bowls; after the match the best of the last innings
  if ! grep -q '^[BW]|' "$pg" 2>/dev/null; then
    [ -f "$pg" ] && t="The scorecard appears as the match goes on" || t="Loading..."; [ -f "$pg" ] && [ "$st" = post ] && t="No scorecard for this match"
    txt "$REG" 54 472 0 0 c "$t"
  else
    IFS='|' read -r _ bt wt <<EOF
$(grep '^N|' "$pg")
EOF
    box 360 723 3 280 BLACK
    for k in "B 24 $bt batting" "W 742 $wt bowling"; do
      x=${k#* }; k=${k%% *}; l=${x%% *}; x=${x#* }; p=$(fitpx REG 50 660 "$(plain "$x")"); txt "$REG" "$p" 360 "$l" $(( W - l - 682 )) c "$x"; y=472
      grep "^$k|" "$pg" | while IFS='|' read -r _ nm a b z; do
        [ $k = B ] && { b="$b balls"; [ "$b" = "1 balls" ] && b="1 ball"; a="$a$z"; } || { b="$b overs"; [ "$b" = "1 overs" ] && b="1 over"; }
        rtxt "$REG" REG 48 $(( y - 25 )) $(( l + 682 )) "$b"; rtxt "$SEMI" SEMI 86 $(( y - 44 )) $(( l + 486 )) "$a"
        p=$(fitpx SEMI 76 $(( 446 - $(textw SEMI 86 "$a") )) "$(plain "$nm")"); txt "$SEMI" "$p" $(( y - p * 516 / 1000 )) $(( l + 10 )) 0 l "$nm"; y=$(( y + 108 ))
      done
    done
  fi
  # the numbers, or after the match both scores
  if [ "$st" = post ]; then
    box 690 723 3 284 BLACK
    for x in "6 $hn|$hs" "724 $an|$as"; do
      l=${x%% *}; x=${x#* }; a=${x#*|}; r=$(( W - l - 718 )); txt "$REG" 60 735 "$l" "$r" c "${x%|*}"; t=${a%%(*}; t=${t% }; [ -n "$t" ] || t="–"
      p=$(fitpx SEMI 130 660 "$t"); txt "$SEMI" "$p" $(( 878 - p * 516 / 1000 )) "$l" "$r" c "$t"
    done; return
  fi
  x=$(grep '^X|' "$pg" 2>/dev/null); t=$(awk -v o="$o" -v all="$all" -v tg="$tg" -v r="$runs" -v x="$x" -v ty="$(echo "$2" | cut -d'|' -f12)" -v now="$(echo "$2" | cut -d'|' -f8)" 'BEGIN {
    split(o, q, "."); b = q[1] * 6 + q[2]; split(x, z, "|")
    if (now ~ /^Innings/ && ty != "Test" && r > 0 && !tg) { print "Target|" r + 1; if (b) printf "Needed|%.2f\n", (r + 1) / all; if (x != "") { print "Fours|" z[2]; print "Sixes|" z[3] }; exit }
    if (!b) exit; left = (ty == "Test") ? 0 : all * 6 - b; rr = sprintf("%.2f", r * 6 / b)
    if (tg > r) { print "To win|" tg - r; if (left > 0) print "Balls left|" left; print "Run rate|" rr; if (left > 0) printf "Needed|%.2f\n", (tg - r) * 6 / left; exit }
    print "Run rate|" rr; if (left > 0) print "Balls left|" left; if (x != "") { print "Fours|" z[2]; print "Sixes|" z[3]; if (left <= 0) print "Extras|" z[4] } }'); n=$(echo "$t" | grep -c .); i=0
  [ "$n" -gt 0 ] || { txt "$REG" 54 804 0 0 c "Numbers appear as the match goes on"; return; }
  echo "$t" | while IFS='|' read -r lb a; do
    x=$(( 6 + 1436 * i / n )); r=$(( W - 6 - 1436 * (i + 1) / n )); txt "$REG" 60 735 "$x" "$r" c "$lb"; txt "$SEMI" 116 818 "$x" "$r" c "$a"
    [ $i -gt 0 ] && box 700 $(( x - 1 )) 3 264 BLACK; i=$((i + 1))
  done
}
timeline() { # timeline MINUTE|HT|FT
  LC_ALL=C awk -F'|' -v now="$1" -v t="$MED_W" '
    function tw(s, p,  i, v) { for (i = 1; i <= length(s); i++) v += WD[substr(s, i, 1)]; return int(v * p / 1000 + 1) }
    function X(m,  k) { for (k = 1; k < segs && m > E[k]; k++); if (m > E[k]) m = E[k]; return int(P[k] + Z[k] * (m - B[k]) / (E[k] - B[k])) }
    function line(k, from, to, w, x) { B[k] = from; E[k] = to; Z[k] = w; P[k] = x; segs = k }
    # place(side, size, rows, how far a name may be from its goal) -> 1 if all fit; L and R are the places
    function place(s, p, rows, far,  i, r, b, best, w, x, a, z, m) {
      split("", end)
      for (i = 1; i <= n[s]; i++) {
        w = tw(T[s, i], p); x = M[s, i] - w / 2; if (x < LO) x = LO; if (x > HI - w) x = HI - w
        best = 0
        for (r = 1; r <= rows; r++) { b = (r in end && end[r] > x) ? end[r] : x; if (!best || b < a) { best = r; a = b } }
        R[s, i] = best; end[best] = a + w + 26 }
      for (r = 1; r <= rows; r++) {     # names that overlap move apart, both as far; then none may be left overlapping
        m = 0; for (i = 1; i <= n[s]; i++) if (R[s, i] == r) { m++; I[m] = i; V[m] = tw(T[s, i], p); x = M[s, i] - V[m] / 2; U[m] = (x < LO) ? LO : (x > HI - V[m]) ? HI - V[m] : x }
        for (b = 0; b < 30; b++) for (i = 1; i < m; i++) { z = U[i] + V[i] + 26 - U[i + 1]; if (z > 0) { U[i] -= z / 2; U[i + 1] += z / 2 } }
        z = LO; for (i = 1; i <= m; i++) { if (U[i] < z) U[i] = z; z = U[i] + V[i] + 26 }
        z = HI; for (i = m; i; i--) { if (U[i] + V[i] > z) U[i] = z - V[i]; z = U[i] - 26; L[s, I[i]] = U[i] } }
      for (i = 1; i <= n[s]; i++) { w = tw(T[s, i], p); x = M[s, i] - w / 2; if (x < LO) x = LO; if (x > HI - w) x = HI - w
        if (L[s, i] < LO || L[s, i] - x > far || x - L[s, i] > far) return 0 }
      return 1 }
    BEGIN { LO = 140; HI = 1424; A = " !\"#$%&\047()*+,-./0123456789:;<=>?@ABCDEFGHIJKLMNOPQRSTUVWXYZ[\\]^_`abcdefghijklmnopqrstuvwxyz{|}~"
      k = split(t, w, " "); for (i = 1; i <= k; i++) WD[substr(A, i, 1)] = w[i]
      for (i = 192; i < 256; i++) WD[sprintf("%c", i)] = 560 }      # other letters: about this wide
    $1 == "E" { i = ++n[$2]; at[$2, i] = $3; K[$2, i] = $4; T[$2, i] = $5; if ($3 > 90) long = 1 }
    END {
      if (now + 0 > 90) long = 1
      cur = (now == "HT") ? 45 : (now == "FT") ? 120 : now + 0
      if (long) { line(1, 0, 45, 389, 140); line(2, 45, 90, 389, 605); line(3, 90, 120, 260, 1070) }
      else { line(1, 0, 45, 557, 140); line(2, 45, 90, 557, 773) }
      for (k = 1; k <= segs; k++) {
        on = (cur >= E[k]) ? 2 : (cur > B[k]) ? 1 : 0; printf "I|seg-%d-%d|%d|491\n", Z[k], on, P[k]
        if (on == 1) { x = X(cur); if (x > P[k] + 9) printf "B|%d|%d\n", P[k] + 9, x - P[k] - 9; printf "I|now|%d|479\n", x - 21 }
        s = (k == 1) ? "HT" : "90\047"; if (k < segs) printf "T|42|478|%d|%s\n", P[k] + Z[k] + 38 - tw(s, 42) / 2, s }
      printf "T|42|478|%d|%s\n", P[segs] + Z[segs] + 14, long ? "120\047" : "90\047"
      for (j = 1; j <= 2; j++) { s = substr("ha", j, 1)
        for (i = 1; i <= n[s]; i++) { x = X(at[s, i]); if (i > 1 && x < M[s, i - 1] + 38) x = M[s, i - 1] + 38; M[s, i] = x }
        z = HI - 17; for (i = n[s]; i; i--) { if (M[s, i] > z) M[s, i] = z; z = M[s, i] - 38 } }
      split("60 46 38 38", px, " "); split("1 2 2 2", rows, " "); split("130 260 9999 9999", far, " ")
      for (k = 1; k <= 4; k++) {
        if (k == 4) for (i in T) sub(/^.* /, "", T[i])
        ok = place("h", px[k], rows[k], far[k]); if (place("a", px[k], rows[k], far[k]) && ok) break }
      if (k > 4) k = 4
      for (j = 1; j <= 2; j++) { s = substr("ha", j, 1)
        for (i = 1; i <= n[s]; i++) {
          printf "I|%s|%d|%d\n", K[s, i], M[s, i] - (K[s, i] == "card" ? 13 : 17), (j == 1) ? 441 : 525
          y = (rows[k] == 1) ? 102 : (R[s, i] == 1) ? 83 : 131; y = (j == 1) ? 500 - y : 500 + y
          printf "T|%d|%d|%d|%s\n", px[k], y - px[k] * 0.516, L[s, i], T[s, i] } }
    }' "$pg" 2>/dev/null
}

# The countdown picker, in two steps: a year of months (tap one), then that month's
# days (tap one to count down to it). Arrows step years or months; tapping the month
# name goes back to the months; a tap anywhere else goes back to the clock.
# State in CDMONTH: "YYYY" = the months of that year, "YYYY M" = the days of a month.
MONTHS="January February March April May June July August September October November December"
cd_geom() { # cd_geom: PY [PM] (empty PM = months), and the grid: PCOLS PCELL PCX PTOP PRH PFIRST PLAST PROWS, and PW, the width of a cell
  set -- $(cat "$CDMONTH" 2>/dev/null)
  Y=$(date +%Y); M=$(num "$(date +%m)"); D=$(num "$(date +%d)")
  PY=${1:-$Y}; PM=$2
  [ "$PY" -lt "$Y" ] && { PY=$Y; PM=""; }
  [ -n "$PM" ] && [ $(( PY * 12 + PM )) -lt $(( Y * 12 + M )) ] && PM=$M
  PCX=6
  if [ -z "$PM" ]; then
    PCOLS=4; PROWS=3; PFIRST=0; PLAST=12; PTOP=146; PCELL=361; PW=353; PRH=263
  else
    PCOLS=7; PFIRST=$(slot1 "$PY" "$PM"); PLAST=$(mdays "$PY" "$PM"); PROWS=$(( (PFIRST + PLAST + 6) / 7 ))
    PTOP=206; PCELL=206; PW=200; PRH=$(( 730 / PROWS ))
  fi
}
cd_past() { # cd_past N: is item N of the grid (a month, or a day) already over?
  if [ -z "$PM" ]; then [ "$PY" = "$Y" ] && [ "$1" -lt "$M" ]
  else [ "$PY$PM" = "$Y$M" ] && [ "$1" -lt "$D" ]; fi
}
cd_hit() { # cd_hit X Y -> prev | next | months | month N | day N | none | back  (call cd_geom first)
  if [ "$2" -lt 136 ]; then
    if [ "$1" -lt 241 ]; then
      if cd_first; then echo none; else echo prev; fi
    elif [ "$1" -ge 1207 ]; then echo next
    elif [ -n "$PM" ]; then echo months
    else echo none; fi
  elif [ "$2" -ge 940 ]; then echo back
  elif [ "$2" -ge "$PTOP" ] && [ "$1" -ge "$PCX" ]; then
    _n=$(( ($2 - PTOP) / PRH * PCOLS + ($1 - PCX) / PCELL - PFIRST + 1 ))
    if [ "$_n" -lt 1 ] || [ "$_n" -gt "$PLAST" ] || cd_past "$_n"; then echo none
    elif [ -z "$PM" ]; then echo "month $_n"; else echo "day $_n"; fi
  else echo none; fi
}
cd_first() { # nothing to choose before what is shown?
  if [ -z "$PM" ]; then [ "$PY" -le "$Y" ]; else [ $(( PY * 12 + PM )) -le $(( Y * 12 + M )) ]; fi
}
cd_blank() { # cd_blank FROM TO: cells of the grid that hold nothing to choose
  _n=$1
  while [ "$_n" -lt "$2" ]; do       # a row, or what is needed of it, at a time
    _e=$(( (_n / PCOLS + 1) * PCOLS )); [ $_e -gt "$2" ] && _e=$2
    box $(( PTOP + _n / PCOLS * PRH )) $(( PCX + _n % PCOLS * PCELL )) $(( (_e - _n) * PCELL - PCELL + PW )) $(( PRH - 8 )) WHITE; _n=$_e
  done
}
view_countdown() { # how long it still is; or, once CDMONTH exists or if no day is set, the picker
  cd_geom; OVER=-O
  countdown || CY=""
  if [ -n "$CY" ] && [ ! -f "$CDMONTH" ]; then
    panel 6 6 1436 918
    if [ "$CIN" = 0 ]; then mid SEMI 420 400 40 1368 Today; u=""; else digits huge 40 "$CIN"; u=days; [ "$CIN" = 1 ] && u=day; mid SEMI 150 670 40 1368 $u; u="until "; fi
    mid SEMI 106 786 40 1368 "$u$(echo "Sunday Monday Tuesday Wednesday Thursday Friday Saturday" | cut -d' ' -f$(( $(dow "$CY" "$CM" "$CD") + 1 ))), $CD $(echo "$MONTHS" | cut -d' ' -f"$CM") $CY"
    cd_sub; [ -n "$sub" ] && mid REG 82 876 40 1368 "$sub"
    button 936 6 713 130 86 "Change the day" on; button 936 729 713 130 86 Close; OVER=""
    return
  fi
  cd_first || button 6 6 230 120 96 "←"
  t=$PY; [ -n "$PM" ] && t="$(echo "$MONTHS" | cut -d' ' -f"$PM") $PY"
  button 6 246 956 120 96 "$t" on; button 6 1212 230 120 96 "→"; button 946 6 1436 120 86 Back
  OVER=-O; img "$DIR/fonts/grids/${PCOLS}x$PROWS.png" "$PCX" "$PTOP"
  # what is before the month, or over; the past days stay readable, without a cell
  n=0; while [ $n -lt "$PLAST" ] && cd_past $(( n + 1 )); do n=$(( n + 1 )); done
  cd_blank 0 $(( PFIRST + n )); cd_blank $(( PFIRST + PLAST )) $(( PCOLS * PROWS ))
  sel=""; if [ -z "$PM" ]; then [ "$CY" = "$PY" ] && sel=$CM; now=$M; [ "$PY" = "$Y" ] || now=0
  else
    [ "$CY$CM" = "$PY$PM" ] && sel=$CD; now=$D; [ "$PY$PM" = "$Y$M" ] || now=0
    [ "$WEEK_START" = mon ] && days="Mon Tue Wed Thu Fri Sat Sun" || days="Sun Mon Tue Wed Thu Fri Sat"
    i=0; for d in $days; do mid SEMI 60 170 $(( PCX + i * PCELL )) "$PW" "$d"; i=$((i + 1)); done
  fi
  d=1
  while [ $d -le "$PLAST" ]; do
    i=$(( PFIRST + d - 1 )); x=$(( PCX + i % PCOLS * PCELL )); y=$(( PTOP + i / PCOLS * PRH )); h=$(( PRH - 8 ))
    t=$d; p=90; [ -z "$PM" ] && { t=$(echo "$MONTHS" | cut -d' ' -f$d); p=76; }
    if [ $d -le $n ]; then [ -n "$PM" ] && mid REG 52 $(( y + h / 2 )) "$x" "$PW" "$t"
    elif [ "$d" = "$sel" ]; then button "$y" "$x" "$PW" "$h" "$p" "$t" on; OVER=-O
    elif [ $d = "$now" ]; then mid MED "$p" $(( y + h / 2 - 16 )) "$x" $(( PW - 1 )) "$t"
      t=today; [ -z "$PM" ] && t="this month"; mid REG 40 $(( y + h / 2 + 34 )) "$x" "$PW" "$t"
    else mid MED "$p" $(( y + h / 2 )) "$x" "$PW" "$t"; fi
    d=$((d + 1))
  done
  OVER=""
}

view_story() { # a story from the news in large text, if need be on more pages; the stories follow each other (next_slide).
  # RSTORY RPAGE RPAGES RSTORIES: what is on the screen
  if [ ! -s "$READAT" ]; then      # just opened: with the story (or message) that was on the screen
    x=$(cat "$NEWSSHOWN" 2>/dev/null); n=""; [ -n "$x" ] && n=$(grep -nxF -- "$x" "$NEWSFILE" 2>/dev/null | head -n 1 | cut -d: -f1)
    { [ -z "$n" ] && [ -n "$x" ] && echo "$x"; cat "$NEWSFILE" 2>/dev/null; } > "$READING"; RFIRST=${n:-1}; echo "$RFIRST 1" > "$READAT"
  fi
  read -r n k < "$READAT"; m=$(grep -c . "$READING")
  IFS='|' read -r RTIME RSRC t sum <<EOT
$(sed -n "${n}p" "$READING")
EOT
  [ -n "$t" ] || { txt "$MED" 72 500 0 0 c "News needs Wi-Fi"; RSTORY=1; RPAGE=1; RPAGES=1; RSTORIES=0; return; }
  panel 158 6 1436 908
  # The largest size at which it all fits; when even the smallest is too large, the rest goes on other pages.
  b=""; c=0; gap=0; [ -n "$sum" ] && gap=48
  for p in 124 116 108 100 92 88 84; do
    [ -n "$sum" ] && [ $p -gt 108 ] && continue
    q=$(( p * 8 / 7 )); a=$(wraps SEMI $q 1360 99 "$t"); z=$(( $(echo "$a" | wc -l) * q * 104 / 100 + gap ))
    [ -n "$sum" ] && { b=$(wraps REG $p 1360 99 "$sum"); c=$(echo "$b" | wc -l); }
    lh=$(( p * 110 / 100 )); [ $(( z + c * lh )) -le 880 ] && break
  done
  f=$(( (880 - z) / lh )); [ $f -lt 1 ] && f=1; r=$(( 880 / lh ))         # lines on the first page and on the others
  pages=1; [ $c -gt $f ] && pages=$(( 1 + (c - f + r - 1) / r )); [ "$k" -gt $pages ] && k=$pages
  if [ "$k" = 1 ]; then
    [ $c -gt $f ] && { c=$f; b=$(echo "$b" | head -n $f); }
    y=$(( 158 + (908 - z - c * lh) / 2 ))
    while IFS= read -r x; do txt "$SEMI" $q "$y" 44 0 l "$x"; y=$(( y + q * 104 / 100 )); done <<EOT
$a
EOT
    [ -n "$sum" ] && { box $(( y + 20 )) 44 1360 3 BLACK; y=$(( y + gap )); }
  else
    b=$(echo "$b" | sed -n "$(( f + (k - 2) * r + 1 )),$(( f + (k - 1) * r ))p"); c=$(echo "$b" | wc -l)
    y=$(( 158 + (908 - c * lh) / 2 ))
  fi
  [ -n "$b" ] && while IFS= read -r x; do txt "$REG" $p "$y" 44 0 l "$x"; y=$(( y + lh )); done <<EOT
$b
EOT
  RSTORY=$n; RPAGE=$k; RPAGES=$pages; RSTORIES=$m
  [ $pages -gt 1 ] && RSRC="$RSRC  ·  $k/$pages"; draw_reading
}
draw_reading() { # the top of that page: the time, the source, how old it is; drawn again every minute
  [ -n "$RTIME" ] || return 0                # no news at all
  panel 6 6 1436 142; OVER=-O
  if [ "$H24" = 1 ]; then x=$(date +%H:%M); else x=$(num "$(date +%I)"):$(date +%M); fi
  txt "$BEBAS" 150 8 40 0 l "$x"; txt "$SEMI" 72 40 0 0 c "$RSRC"
  x=$(ago "$RTIME"); txt "$REG" 72 40 $(( 1408 - $(textw REG 72 "$x") )) 0 l "$x"; OVER=""
}
next_slide() { # the next page or story; fails when all stories have been shown, from the one it began with (RFIRST)
  if [ "$RPAGE" -lt "$RPAGES" ]; then echo "$RSTORY $((RPAGE + 1))" > "$READAT"; return; fi
  [ "$RSTORIES" -gt 1 ] && _s=$(( RSTORY % RSTORIES + 1 )) && [ $_s != "$RFIRST" ] && echo "$_s 1" > "$READAT"
}

draw_view() { # draw_view NAME: one of the full-screen views
  layout
  box 0 0 "$W" "$H" WHITE
  case "$1" in
    time) view_time;; stopwatch) view_stopwatch;; timer) view_timer;; timeup) view_timeup;; weather) view_weather;; aqi) view_aqi;;
    holidays) view_holidays;; calendar) view_calendar;; matches) view_matches;; countdown) view_countdown;;
    league:*) view_league "${1#*:}";; table:*) view_table "${1#*:}";;
    match:*) view_match "${1#*:}";;
    story) view_story;;
  esac
}
section_at() { # section_at X Y -> which part of the screen is there
  if [ "$NEWS" != off ] && [ "$2" -ge $(( NY - 5 )) ]; then echo story
  elif [ "$1" -lt "$LW" ]; then
    timer_state; sw_state
    if [ "$2" -lt $(( DTOP - 12 )) ]; then echo time
    elif [ "$1" -ge 404 ] && [ "$2" -lt $(( BDY + 76 )) ] && badges; then if [ "$1" -lt 654 ]; then echo stopwatch; else echo timer; fi
    elif [ "$1" -ge "$BDX" ] && [ "$2" -lt $(( BDY + 76 )) ] && [ "$TS$SS_" != setoff ]; then if [ "$SS_" = on ]; then echo stopwatch; else echo timer; fi
    elif [ "$MATCHES" = off ] || [ "$2" -lt $(( MP - 5 )) ]; then echo calendar        # the date too
    else   # a match opens its own page
      row=$(( $2 < MP + MPH / 2 ? 1 : 2 )); m=$(cut -d'|' -f$row "$SHOWN" 2>/dev/null)
      if [ -n "$m" ]; then echo "match:$m"; else echo matches; fi
    fi
  elif [ "$2" -lt $(( C2 - 5 )) ]; then echo weather
  elif [ $C2H -gt 0 ] && [ "$2" -lt $(( C2 + C2H + 5 )) ]; then
    if [ "$MIDDLE_CARD" = countdown ]; then echo countdown; else echo aqi; fi
  elif [ $C3H -gt 0 ]; then echo holidays
  fi
}

# ---- Full screen ------------------------------------------------------------------
draw_all() {
  layout; STALE=$(stale)
  box 0 0 "$W" "$H" WHITE
  panel 6 "$XL" "$FLW" 464; draw_time
  draw_cards
  if [ "$MATCHES" = off ] || [ "$NEWS" = off ]; then panel "$CP" "$XL" "$FLW" "$CPH"; draw_calendar; fi
  [ "$MATCHES" != off ] && { panel "$MP" "$XL" "$FLW" "$MPH"; draw_matches; }
  [ "$NEWS" != off ] && { panel "$NY" "$XL" "$FW" "$NH"; draw_news; }
  touch "$DRAWN"
}

# ---- Ready-made pictures: a page takes up to 2 seconds to draw, and its picture 10 ms to copy ----
pic_save() { # pic_save NAME: what is drawn now
  [ -n "$PICSIZE" ] || { PICSIZE=$(cat /sys/class/graphics/fb0/stride 2>/dev/null); PICSIZE=$(( ${PICSIZE:-0} * H )); mkdir -p "$PICS"; }
  [ "$PICSIZE" -gt 0 ] && dd if="$FB" of="$PICS/$1.new" bs="$PICSIZE" count=1 2>/dev/null && mv "$PICS/$1.new" "$PICS/$1"
}
give_way() { [ -f "$VIEWFLAG" ] && exit 1; return 0; }      # while a page is made ready (MAKING, in its subshell): a tap stops that at once
pic_load() { [ -s "$PICS/$1" ] && cat "$PICS/$1" > "$FB"; }
pic_key() { # pic_key VIEW: all that its page depends on; nothing if it is always drawn anew
  case $1 in
    weather) load_weather; [ -n "$T" ] && echo "$(date +%Y%m%d%H) $(stale) $(icon "$C") $(cksum < "$WEATHER")";;
    holidays) date +%Y%m%d;;
    time) echo "$(date +%Y%m%d%H%M) $(cat "$WEATHER" 2>/dev/null | cksum)";;
    stopwatch) sw_state; [ "$SS_" = off ] && echo "$(date +%Y%m%d%H%M) $SV";;
    timer) timer_state; [ "$TS" != on ] && echo "$(date +%Y%m%d%H%M) $TS $TV $TM";;
    calendar) cal_month; echo "$(date +%Y%m%d) $CALY $CALM";;
    matches|league:*) [ -z "$LISTSHOWN" ] || echo "$(date +%Y%m%d) $(echo "$LISTSHOWN" | cksum)";;      # after list_seen
    match:*) _x=${1#*:}; [ -s "$MPAGE-$_x" ] || return 0       # the lists, the page, and which of them is newer (see view_match)
      _at=0; { read -r _at _ < "$MPAGE-$_x.at"; } 2>/dev/null; _ok=0; { read -r _ok < "$MATCHES_OK"; } 2>/dev/null; [ "${_at:-0}" -ge "${_ok:-0}" ]; _ok=$?
      echo "$(date +%Y%m%d) $_ok $(next_matches 1 "$_x" | cksum) $(cat "$MATCHFILE" "$CRICKFILE" 2>/dev/null | awk -F'|' -v e="$_x" '$16 == e' | cksum) $(cksum < "$MPAGE-$_x")";;
    table:*) [ -s "$TABLES-${1#*:}" ] && cksum < "$TABLES-${1#*:}";;
    countdown) [ ! -f "$CDMONTH" ] && [ -s "$CDFILE" ] && echo "$(date +%Y%m%d) $(cat "$CDFILE")";;
  esac
}
pic_ready() { [ -n "$2" ] && [ -s "$PICS/$1" ] && [ "$(cat "$PICS/$1.key" 2>/dev/null)" = "$2" ]; }      # pic_ready VIEW KEY
pic_name() { # pic_name VIEW: of its picture; the calendar has one for each month
  case $1 in calendar) cal_month; echo "calendar-$CALY-$CALM";; *) echo "$1";; esac
}
page_key() { # page_key VIEW: sets PN and PK, the name and the key of its picture
  case $1 in matches|league:*) list_seen "$1"; LISTREADY=1;; *) LISTREADY="";; esac
  PN=$(pic_name "$1"); PK=$(pic_key "$1")
}
open_page() { # draw a view, or copy its picture if nothing has changed since
  page_key "$1"
  if pic_ready "$PN" "$PK" && pic_load "$PN"; then
    layout; case $1 in match:*) read -r MPT < "$MPAGE-${1#*:}";; esac
  else
    set -- "$1" "$PN" "$PK"; draw_view "$1"            # which opens the page of the table for that of a league
    [ -n "$MAKING" ] && give_way                       # only part of it may be drawn
    [ -n "$3" ] && pic_save "$2" && echo "$3" > "$PICS/$2.key"
  fi
  LISTREADY=""
}
prepare_page() { # on the home screen: make the picture of one page that has none; fails once all are ready
  case $(date +%S) in 5[789]) return 0;; esac     # later: the time is about to change
  [ -n "$PREPQ" ] || prepare_queue
  while [ -n "$PREPQ" ]; do                       # the pages not yet looked at in this round
    [ -f "$VIEWFLAG" ] && return 1                # a tap goes first
    _v=${PREPQ%% *}; PREPQ=${PREPQ#* }
    if [ "$_v" = months ]; then prepare_month 1 && return 0; else make_page "$_v" && return 0; fi
  done
  return 1
}
prepare_next() { # every round of the main loop. Not in one that has shown something: pages are drawn in the same memory that the screen is still being updated from
  if [ -n "$SETTLE" ]; then SETTLE=""
  elif [ -n "$PREPARE" ] && [ ! -f "$VIEWFLAG" ]; then
    case $VIEW in main) prepare_page || PREPARE="";; calendar) prepare_month || PREPARE="";; esac
  fi
}
prepare_queue() {
  PREPQ="weather holidays countdown calendar "; _m=""
  [ "$MATCHES" = off ] || {
    _m=$(tr '|' ' ' < "$SHOWN" 2>/dev/null); for _v in $_m; do PREPQ="${PREPQ}match:$_v "; done; PREPQ="${PREPQ}matches "
    for _v in $MATCHES; do PREPQ="${PREPQ}table:$_v "; [ -s "$TABLES-$_v" ] && PREPQ="${PREPQ}league:$_v "; done
    for _v in $(tr '|' ' ' < "$AHEAD" 2>/dev/null); do case " $_m " in *" $_v "*) ;; *) _m="$_m $_v"; PREPQ="${PREPQ}match:$_v ";; esac; done; }      # the others on the page with all matches
  PREPQ="${PREPQ}months time stopwatch timer "    # the month after; the last three every minute
  _y=$(date +%Y); _n=$(num "$(date +%m)"); _m="$_m calendar-$_y-$_n calendar-$(( _y + _n / 12 ))-$(( _n % 12 + 1 ))"
  for _v in "$PICS"/match:*.key "$PICS"/calendar-*.key; do   # those of other matches and months go
    _v=${_v%.key}; case " $_m " in *" ${_v##*match:} "*|*" ${_v##*/} "*) ;; *) rm -f "$_v" "$_v.key";; esac; done
}
make_page() { # make_page VIEW: its picture, unless there is one (then it fails); nothing is shown
  page_key "$1"; [ -n "$PK" ] || return 1
  pic_ready "$PN" "$PK" && return 1
  _free=$(df -k "$DIR" 2>/dev/null | awk 'END { print $(NF - 2) }'); [ "${_free:-99999}" -ge 12000 ] || return 1      # pictures take 1.5 MB each of the memory disk
  pic_save back || return 1
  ( MAKING=1; draw_view "$1" )                    # not shown: there is no refresh. In a subshell, so its variables stay there
  [ -f "$VIEWFLAG" ] && { pic_load back; return 1; }
  pic_save "$PN" && echo "$PK" > "$PICS/$PN.key"
  pic_load back
}
prepare_month() { # prepare_month [1]: while the calendar is open, the month after, then the one before (1: not that); fails if they are ready
  cal_month
  for _v in "$(( CALY + CALM / 12 )) $(( CALM % 12 + 1 ))" "$(( CALM == 1 ? CALY - 1 : CALY )) $(( CALM == 1 ? 12 : CALM - 1 ))"; do
    echo "$_v" > "$CALMONTH.x"; _c=$CALMONTH; CALMONTH=$CALMONTH.x; make_page calendar; _r=$?; CALMONTH=$_c; rm -f "$CALMONTH.x"
    [ $_r = 0 ] && return 0; [ -n "$1" ] && return 1
  done
  return 1
}
leave_home() { # keep the picture of the home screen, with the minute it shows; not if a new day has just begun and isn't drawn yet
  HOMEMIN=$lastmin; HOMEDAY=""
  [ "$(date +%d)" = "$lastday" ] && pic_save home && { HOMEDAY=$(date +%Y%m%d); HOMECD=$(cat "$CDFILE" 2>/dev/null); }
}
show_home() { # show_home VIEW-BEFORE: back to the home screen; HOMELATE=1: call home_late once it is shown
  HOMELATE=""
  if [ -n "$1" ] && [ "$1" != main ] && [ "$HOMEDAY" = "$(date +%Y%m%d)" ] && [ "$HOMECD" = "$(cat "$CDFILE" 2>/dev/null)" ] &&
     ! [ "$WEATHER" -nt "$DRAWN" ] && [ "$(stale)" = "$STALE" ] && pic_load home; then
    layout; timer_state; sw_state; HOMELATE=1
    if [ "$(date +%H%M)" != "$HOMEMIN" ] || [ -n "$BADGE$SWBADGE" ] || [ "$TS$SS_" != setoff ]; then draw_time; fi
  else draw_all; fi
  HOMEDAY=""
}
home_late() { # what may have changed meanwhile, but need not hold up the page
  if [ "$NEWS" != off ] && [ "$(date +%H%M)" != "$HOMEMIN" ]; then draw_news; refresh_news; fi
  matches_changed && redraw_matches
  HOMELATE=""
}

# ---- Touch input --------------------------------------------------------------------
readev() { # print "type code value" for one 16-byte input_event from fd 3
  if [ "$OD" = 1 ]; then set -- $(dd bs=16 count=1 <&3 2>/dev/null | od -An -tu2)
  else set -- $(dd bs=16 count=1 <&3 2>/dev/null | hexdump -v -e '8/2 "%u " "\n"'); fi
  [ $# -ge 8 ] && echo "$5 $6 $7" 2>/dev/null   # quiet if the clock that started us is gone
}
on_tap() { # $1,$2 raw touch position
  tx=$1; ty=$2                           # what is not needed to act on the tap waits until after it: each program started takes time
  if [ -n "$POWERDEV" ]; then             # the power button exits, so taps open views
    [ -n "$TAPOK" ] || { now=$(date +%s); [ $((now - START)) -ge 3 ] || return; TAPOK=1; }
    sx=$(( 1447 - ty )); sy=$tx           # raw touch is in upright-portrait pixels
    cur=""; { read -r cur < "$VIEWCUR"; } 2>/dev/null
    if [ "$cur" = countdown ]; then        # the picker: step months, or pick a day
      cd_geom; set -- $(cd_hit "$sx" "$sy")
      if [ ! -f "$CDMONTH" ] && countdown; then       # not the picker yet: its left button opens it
set -- main; [ "$sy" -ge 930 ] && [ "$sx" -lt 724 ] && set -- change
      fi
      case $1 in
        prev|next) s=1; [ $1 = prev ] && s=-1
          if [ -z "$PM" ]; then echo $(( PY + s )) > "$CDMONTH"
          else PM=$(( PM + s ))
            [ $PM -lt 1 ] && { PM=12; PY=$(( PY - 1 )); }; [ $PM -gt 12 ] && { PM=1; PY=$(( PY + 1 )); }
            echo "$PY $PM" > "$CDMONTH"
          fi; v=countdown;;
        months) echo "$PY" > "$CDMONTH"; v=countdown;;
        month) echo "$PY $2" > "$CDMONTH"; v=countdown;;
        day) printf '%04d-%02d-%02d\n' "$PY" "$PM" "$2" > "$CDFILE"; log "countdown set to $(cat "$CDFILE")"; v=main;;
        change) echo "$CY $CM" > "$CDMONTH"; v=countdown;;
        none) v="";;
        back) v=main; if countdown; then rm -f "$CDMONTH"; v=countdown; fi;;
        *) v=main;;
      esac
    elif [ "$cur" = calendar ]; then v=$(cal_tap "$sx" "$sy")
    elif [ "$cur" != main ] && v=$(tool_tap "$cur" "$sx" "$sy"); then :
    elif [ "$cur" != main ]; then v=main
      case "$cur" in match:*)              # its button opens the league's table
        l=$(awk -F'|' -v e="${cur#*:}" '$16 == e { sub(/^[^:]*:/, "", $13); print $13; exit }' "$MATCHFILE" 2>/dev/null)
        [ -n "$l" ] && [ "$sy" -ge 980 ] && { if [ "$sx" -lt 341 ]; then v=league:$l; elif [ "$sx" -lt 720 ]; then v=matches; fi; }
        [ -z "$l" ] && [ "$sy" -ge 980 ] && [ "$sx" -lt 341 ] && v=matches;;
        matches) l=$(sed -n "$(( sy / 267 * 2 + (sx >= 724) + 1 ))p" "$LISTED" 2>/dev/null); [ -n "$l" ] && v=match:$l;;
      esac
    else
      layout; v=$(section_at "$sx" "$sy")
      [ "$v" = story ] && rm -f "$READAT"
      [ "$v" = countdown ] && rm -f "$CDMONTH"
      [ "$v" = calendar ] && rm -f "$CALMONTH"
    fi
    [ -n "$v" ] && { echo "$v" > "$VIEWFLAG.$$" && mv "$VIEWFLAG.$$" "$VIEWFLAG"; wake; }
    log "tap at $sx,$sy -> ${v:-nothing} (raw $tx,$ty)"
    return
  fi
  log "touch raw=$tx,$ty"
  now=$(date +%s); [ $((now - START)) -ge 10 ] || return
  keep=""
  for t in $seen; do [ $((now - t)) -lt 5 ] && keep="$keep $t"; done
  case " $keep " in *" $now "*) ;; *) keep="$keep $now";; esac
  seen=$keep
  [ $(echo $seen | wc -w) -ge 3 ] && { log "exit gesture"; touch "$STOP"; wake; }
}
power_loop() { # a press of the power button (KEY_POWER, released) exits the clock
  exec 3< "$1"
  while [ ! -f "$STOP" ]; do
    ev=$(readev) || continue
    [ -n "$ev" ] || { sleep 1; continue; }
    set -- $ev
    if [ "$1:$2:$3" = 1:116:0 ] && [ $(( $(date +%s) - START )) -ge 5 ]; then
      log "power button: exit"; touch "$STOP"; wake
    fi
  done
}
touch_loop() { # a tap counts as soon as the finger lands, at the end of its first report (0:0); lifting it only ends it
  exec 3< "$1"
  tx=0; ty=0; down=0; seen=""
  while [ ! -f "$STOP" ]; do
    # All events that are waiting, one on a line: a finger sends hundreds a second.
    if [ "$OD" = 1 ]; then evs=$(dd bs=1024 count=1 <&3 2>/dev/null | od -v -An -tu2)
    else evs=$(dd bs=1024 count=1 <&3 2>/dev/null | hexdump -v -e '8/2 "%u " "\n"'); fi
    [ -n "$evs" ] || { sleep 1; continue; }
    while read -r _ _ _ _ et ec ev _; do
      if [ $down = 0 ]; then
        case "$et:$ec:$ev" in 1:330:0|3:57:65535) ;;            # release events: not a press
          3:53:*|3:0:*|3:54:*|3:1:*|1:330:*|3:57:*) down=1; told="";; esac
      fi
      case "$et:$ec" in
        3:53|3:0) tx=$ev;;
        3:54|3:1) ty=$ev;;
        0:0) [ $down = 1 ] && [ -z "$told" ] && { told=1; on_tap $tx $ty < /dev/null; };;
        1:330|3:57)
          case "$et:$ec:$ev" in 1:330:0|3:57:65535)
            [ $down = 1 ] && [ -z "$told" ] && on_tap $tx $ty < /dev/null; down=0;;
          esac;;
      esac
    done <<EOF
$evs
EOF
  done
}
wake() { [ -n "$WAKEFD" ] && echo x >&4; }      # the main loop must look now
seconds_run() { # are seconds counting on the screen? After tick. On the home screen a stopwatch shows only minutes from an hour on
  case "$VIEW" in
    timeup) ;;
    stopwatch) [ "$SS_" = on ];;
    timer) [ "$TS" = on ];;
    main) [ "$TS" = on ] || { [ "$SS_" = on ] && [ "$SV" -lt 36000 ]; };;
    *) return 1;;
  esac
}
nap() { # wait in the main loop: a second or until a tap; a fifth of a second (busybox usleep) while seconds count
  seconds_run && { usleep 200000 2>/dev/null || sleep 1; return; }
  if [ -n "$WAKEFD" ]; then read -t 1 -r _z <&4; return 0; fi
  if [ "$VIEW" != main ]; then usleep 200000 2>/dev/null || sleep 1; else sleep 1; fi
}

# ---- Watching over the clock (bin/watchdog.sh restarts it when it crashes or freezes) ----
beat() { date +%s > "$BEAT-$1.new" && mv "$BEAT-$1.new" "$BEAT-$1"; }
start_helper() { # start_helper NAME: run a background loop; HELPERS are their names, P_NAME its process
  case $1 in
    touch) touch_loop "$TOUCHDEV" & ;;
    power) power_loop "$POWERDEV" & ;;
    weather) weather_loop & ;;
    matches) matches_loop & ;;
    news) news_loop & ;;
    sync) sync_loop & ;;
  esac
  eval "P_$1=$!"
  case " $HELPERS " in *" $1 "*) ;; *) HELPERS="$HELPERS $1";; esac
  PIDS=""; for _h in $HELPERS; do eval "PIDS=\"\$PIDS \$P_$_h\""; done
  echo $PIDS > /tmp/tableclock.pids
}
watch_helpers() { # start a loop again that died or hangs; fails after 5 in an hour
  for _h in $HELPERS; do
    eval "_p=\$P_$_h"; _b=$(cat "$BEAT-$_h" 2>/dev/null); _y=""
    case $_h in weather) _l=$((WEATHER_EVERY + 900));; news) _l=$((NEWS_EVERY + 900));; *) _l=1800;; esac     # the most seconds between two beats
    if ! kill -0 "$_p" 2>/dev/null; then _y="has died"
    elif [ -n "$_b" ] && [ $(( $(date +%s) - _b )) -gt $_l ]; then _y="hangs"; fi
    [ -n "$_y" ] || continue
    HFAILS=$(( ${HFAILS:-0} + 1 ))
    [ $HFAILS -gt 5 ] && { log "watch: $_h $_y, too often; restarting the clock"; return 1; }
    log "watch: $_h $_y; starting it again"
    pkill -9 -P "$_p" 2>/dev/null; kill -9 "$_p" 2>/dev/null; rm -f "$BEAT-$_h"
    start_helper "$_h"
  done
}
watch_over() { # once a minute; fails if only a restart can help. REDRAW=1: the screen must be drawn again
  watch_helpers || return 1
  [ "${DRAWBAD:-0}" -ge 3 ] && { log "watch: drawing fails; restarting the clock"; return 1; }
  # the normal Kindle screen came back, or something turned the picture
  if status lab126_gui 2>/dev/null | grep -q 'start/'; then
    log "watch: the Kindle UI is running; stopping it"
    trap '' TERM HUP; stop lab126_gui; sleep 5; trap cleanup INT TERM; REDRAW=1
  fi
  if [ -n "$FBROT" ] && [ "$(cat /sys/class/graphics/fb0/rotate 2>/dev/null)" != "$FBROT" ]; then
    log "watch: the screen was turned; turning it back"
    echo "$ROT" > /sys/class/graphics/fb0/rotate 2>/dev/null; REDRAW=1
  fi
  # who watches the watchdog
  if [ -f /tmp/tableclock-watchdog.sh ] && ! kill -0 "$(cat /tmp/tableclock-watchdog.pid 2>/dev/null)" 2>/dev/null; then
    log "watch: the watchdog has died; starting it again"
    setsid nohup /bin/sh /tmp/tableclock-watchdog.sh < /dev/null >> "$SRC/watchdog.log" 2>&1 &
  fi
  limit_charge
  if [ $((MINS % 60)) -eq 0 ]; then HFAILS=0; log "health: $(health)"; fi
  return 0
}
charging() { # charging on|hold|drain: normal charging; run from the cable and rest the battery; run from the battery
  case $1 in on) echo 1 > "$CHARGER/allow_charging";; hold) echo 4 > "$CHARGER/mode";; drain) echo 0 > "$CHARGER/mode";; esac 2>/dev/null
  if [ "$1" = on ]; then rm -f "$LIMITED"; else [ -f "$LIMITED" ] || touch "$LIMITED"; fi     # LIMITED: charging must be turned back on
}
limit_charge() { # once a minute: keep the battery between CHARGE_LIMIT - 5 and CHARGE_LIMIT percent; always at 100% wears it out
  [ -f "$CHARGER/mode" ] || return 0
  case $CHARGE_LIMIT in [6-9][0-9]) ;; *) [ ! -f "$LIMITED" ] || { charging on; log "charging: no limit; charging normally"; }; return 0;; esac
  [ "$(cat "$CHARGER/connected" 2>/dev/null)" = 1 ] || return 0      # no cable; once it is back, the Kindle charges normally until we get here
  set -- $(battery); _m=$(cat "$CHARGER/mode" 2>/dev/null)
  case $1 in ""|*[!0-9]*) _w=on;; *)
    if [ "$1" -le $((CHARGE_LIMIT - 5)) ]; then _w=on
    elif [ "$1" -ge $((CHARGE_LIMIT + 2)) ]; then _w=drain
    elif [ "$1" -gt "$CHARGE_LIMIT" ] && [ "$_m" = 0 ]; then _w=drain
    elif [ "$1" -lt "$CHARGE_LIMIT" ] && [ "$_m" = 5 ]; then _w=on
    else _w=hold; fi;;
  esac
  case $_w:$_m in on:5|hold:4|drain:0) ;; *) charging $_w;; esac
  [ "$_w" = "$CHGWAS" ] && return 0
  CHGWAS=$_w
  case $_w in on) _t="charging to $CHARGE_LIMIT%";; hold) _t="running from the cable, the battery rests";; drain) _t="running from the battery down to $CHARGE_LIMIT%";; esac
  log "charging: battery at ${1:-?}%, $_t (mode $_m, now $(cat "$CHARGER/mode" 2>/dev/null))"
}
battery() { # "99 Full": percent and state, nothing if unknown
  for _d in /sys/class/power_supply/*; do
    [ -f "$_d/capacity" ] && { echo "$(cat "$_d/capacity") $(cat "$_d/status" 2>/dev/null)"; return; }
  done
}
charged() { # charged STATE: is the battery being charged now? (the state the Kindle gives lags behind limit_charge)
  if [ -f "$CHARGER/mode" ]; then [ "$(cat "$CHARGER/mode" 2>/dev/null)" = 5 ] && [ "$(cat "$CHARGER/connected" 2>/dev/null)" = 1 ] && [ "$1" != Full ]
  else [ "$1" = Charging ]; fi
}
online() { # when the internet last worked (epoch), nothing if not yet
  for _f in "$WEATHER_OK" "$MATCHES_OK" "$NEWS_OK"; do [ -s "$_f" ] && echo "$(cat "$_f")"; done | sort -n | tail -n 1
}
health() {
  _n=$(date +%s); _o=$(online)
  echo "battery $(battery), $(awk '/^(MemFree|Buffers|Cached):/ { s += $2 } END { printf "%d", s / 1024 }' /proc/meminfo 2>/dev/null) MB memory free, internet $(( (_n - ${_o:-0}) / 60 )) min ago, $(df -k /mnt/us 2>/dev/null | awk 'END { printf "%d", $(NF - 2) / 1024 }') MB storage free"
}
trouble() { # what only the owner can solve, as a story for the news section (see NEWSFILE)
  _n=$(date +%s); set -- $(battery)
  if [ -n "$1" ] && [ "$1" -le 30 ]; then
    case $2 in Charging|Full) ;; *) echo "$_n|Clock|Battery at $1%: plug in the Kindle|The Kindle is not charging. Check the cable and the charger."; return;; esac
  fi
  _o=$(online); _o=${_o:-$START}; [ -n "$_o" ] || return
  # no internet for an hour: every other minute, between the stories
  if [ $((_n - _o)) -ge 3600 ] && { [ $((_n / 60 % 2)) -eq 0 ] || [ ! -s "$NEWSFILE" ]; }; then
    set -- $(local_time "$_o")
    echo "$_n|Clock|No internet since $([ $((_n - _o)) -ge 72000 ] && echo "$3 $(echo "$MONS" | cut -d' ' -f"$2"), ")$(hm "$4")|The weather, matches and news can't be updated. The clock keeps trying to connect by itself. If this lasts, check the Wi-Fi router."
  fi
}
time_off() { # time_off URL -> twice the seconds that server is ahead of us (it answers halfway through the request)
  _n=$(date +%s); _s=$(curl -sI -m 10 "$1" 2>/dev/null | tr -d '\r' | awk "$UTC_EPOCH"'
    tolower($1) == "date:" && $6 ~ /^[0-9][0-9]:[0-9][0-9]:[0-9][0-9]$/ && (m = index("JanFebMarAprMayJunJulAugSepOctNovDec", $4)) {
      printf "%d\n", ep(sprintf("%04d-%02d-%02dT%s", $5, (m + 2) / 3, $3, $6)) + substr($6, 7, 2); exit }')
  [ -n "$_s" ] && echo $(( 2 * _s - _n - $(date +%s) ))
}
check_time() { # once an hour: correct the Kindle's time if two servers agree that it is 3 seconds off or more
  _n=$(date +%s); [ $((_n - ${TIMEAT:-0})) -ge 3600 ] || [ "$_n" -lt "${TIMEAT:-0}" ] || return 0
  _a=$(time_off http://api.open-meteo.com/); [ -n "$_a" ] || return 0
  _b=$(time_off http://site.api.espn.com/); [ -n "$_b" ] || return 0
  TIMEAT=$_n; _d=$((_a - _b)); [ ${_d#-} -le 6 ] && [ ${_a#-} -ge 5 ] && [ ${_b#-} -ge 5 ] || return 0
  _a=$(( (_a + 1000001) / 2 - 500000 ))     # half of it, rounded up: setting the time starts a new second
  if date -s "@$(( $(date +%s) + _a ))" >/dev/null 2>&1; then
    date +%s > /tmp/tableclock.alive.t && mv /tmp/tableclock.alive.t /tmp/tableclock.alive      # not a frozen clock
    for _h in weather matches news sync; do [ -f "$BEAT-$_h" ] && beat $_h; done
    TIMEAT=$(date +%s); log "watch: the time was off by $((0 - _a)) s; corrected"
  else log "watch: the time is off by $((0 - _a)) s; could not set it"; fi
}

# ---- Preview mode (used on the Mac to render the layout) -----------------------------
if [ -n "$PREVIEW" ]; then
  [ -n "$PREVIEW_WEATHER" ] && update_weather >&2
  [ -n "$PREVIEW_WEATHER" ] && [ "$MATCHES" != off ] && update_matches >&2
  [ -n "$PREVIEW_WEATHER" ] && [ "$MATCHES" != off ] && [ "$CRICKET" != off ] && update_cricket >&2
  case "$PREVIEW_VIEW" in league:*) update_tables;; match:*) update_tables; update_match "${PREVIEW_VIEW#*:}";; esac
  [ -n "$PREVIEW_SET" ] && echo "$PREVIEW_SET" >> "$WEATHER"   # e.g. "C=61 T=-10"
  [ -n "$PREVIEW_AGE" ] && echo $(( $(date +%s) - PREVIEW_AGE )) > "$WEATHER_OK"   # pretend the weather is this old
  [ -n "$PREVIEW_WEATHER" ] && [ "$NEWS" != off ] && { update_news >&2; layout; draw_news >/dev/null; }
  if [ -n "$PREVIEW_VIEW" ]; then draw_view "$PREVIEW_VIEW"; else draw_all; fi; refresh; exit 0
fi

# ---- Main -----------------------------------------------------------------------------

cleanup() {
  log "stopping"
  touch /tmp/tableclock.exited   # tells the watchdog this was on purpose
  for p in $PIDS; do kill "$p" 2>/dev/null; done
  rm -f "$STOP" "$VIEWFLAG" "$VIEWCUR" "$CDMONTH" "$SWFILE" "$TMFILE"
  echo 3 > /sys/class/graphics/fb0/rotate 2>/dev/null   # upright again for the Kindle UI
  [ -f "$WIFIOFF" ] && wifi_on
  [ -f "$LIMITED" ] && charging on
  lipc-set-prop com.lab126.powerd preventScreenSaver 0
  start lab126_gui 2>/dev/null || /etc/init.d/framework start 2>/dev/null
  exit 0
}

log "start"
echo $$ > /tmp/tableclock.pid
date +%s > /tmp/tableclock.alive.$$ && mv /tmp/tableclock.alive.$$ /tmp/tableclock.alive   # heartbeat for bin/watchdog.sh
rm -f "$STOP" "$RESTART" "$VIEWFLAG"
VIEW=main; echo main > "$VIEWCUR"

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
if echo x | od -v -An -tu2 >/dev/null 2>&1; then OD=1; else OD=0; fi
log "touch device: $TOUCHDEV, power button: ${POWERDEV:-none, three taps exit} (od=$OD)"
START=$(date +%s)
rm -f "$BEAT"-* "$WAKE"
mkfifo "$WAKE" 2>/dev/null; [ -p "$WAKE" ] && { exec 4<> "$WAKE"; WAKEFD=4; }      # before the helpers, which write to it
[ -n "$TOUCHDEV" ] && start_helper touch
[ -n "$POWERDEV" ] && start_helper power
start_helper weather
[ "$MATCHES" != off ] && start_helper matches
[ "$NEWS" != off ] && start_helper news
[ -n "$SYNC_HOST" ] && [ -n "$SYNC_KEY" ] && start_helper sync

echo "$ROT" > /sys/class/graphics/fb0/rotate 2>/dev/null || log "could not set rotation $ROT"
FBROT=$(cat /sys/class/graphics/fb0/rotate 2>/dev/null); log "rotation $ROT (fb=$FBROT)"
sleep 2   # give the first weather fetch a moment
draw_all; refresh flash
lastmin=$(date +%H%M); lastday=$(date +%d); PREPARE=1; MINS=0   # not a short name: the views use those, and a word in here would stop the clock
while [ ! -f "$STOP" ]; do
  if [ -f "$RESTART" ]; then   # an update arrived: start the new version, keep the UI stopped
    rm -f "$RESTART"; log "restarting with the update"
    for p in $PIDS; do kill "$p" 2>/dev/null; done
    sh "$SRC/bin/start.sh"; exit 0
  fi
  if [ -f "$VIEWFLAG" ]; then   # a tap: open a section full screen, or go back to the clock
    v=$(cat "$VIEWFLAG"); rm -f "$VIEWFLAG"; t0=$(date +%s)
    was=$VIEW
    HOMELATE=""; [ "$was" = main ] && [ "$v" != main ] && leave_home
    if [ "$v" = main ]; then VIEW=main; rm -f "$CALMONTH"; show_home "$was"
    elif [ "$v" = "$was" ] && { [ "$v" = stopwatch ] || [ "$v" = timer ]; }; then VIEWAT=$(date +%s); tool_again; continue      # one of its buttons
    else VIEW=$v; VIEWAT=$(date +%s); case "$VIEW" in match:*) open_match "${VIEW#*:}";; esac; open_page "$VIEW"; fi
    echo "$VIEW" > "$VIEWCUR"
    show_page
    [ -n "$HOMELATE" ] && home_late
    PREPARE=1; PREPQ=""; SLIDEAT=$(( $(date +%s) + SLIDE_EVERY ))
    log "view: $VIEW ($(( $(date +%s) - t0 )) s)"
  fi
  tick || continue
  clean_page
  # The page of a match: fetch it in the background, and draw it when it arrives. While the
  # match is on, that is every minute, and the page stays until tapped.
  case "$VIEW" in match:*)
    now=$(date +%s)
    if [ "$now" -ge "$MNEXT" ]; then
      if match_on "$MID"; then VIEWAT=$now; MNEXT=$((now + 60)); else MNEXT=$((now + 3600)); fi
      update_match "$MID" &
    fi
    x=""; [ -f "$MPAGE-$MID" ] && read -r x < "$MPAGE-$MID"
    [ "$x" = "$MPT" ] || { t0=$now; draw_view "$VIEW"; refresh; log "match page updated ($(( $(date +%s) - t0 )) s)"; };;
  esac
  case "$VIEW" in matches|league:*) list_again "$(date +%H%M)";; esac
  if [ "$VIEW" = story ] && [ "$(date +%s)" -ge "${SLIDEAT:-0}" ]; then
    SLIDEAT=$(( $(date +%s) + SLIDE_EVERY ))
    if next_slide; then
      draw_view story; SLIDES=$(( ${SLIDES:-0} + 1 ))
      if [ $((SLIDES % 6)) -eq 0 ]; then refresh flash; else refresh soft; fi      # a flash now and then, against ghosts
    else echo main > "$VIEWFLAG"; log "news: all stories shown"; continue; fi
  fi
  # Views go back by themselves after VIEW_TIMEOUT; the big clock stays until tapped, the news until all is shown.
  case "$VIEW" in story) VIEWAT=$(date +%s);; esac
  if [ "$VIEW" != main ] && [ "$VIEW" != time ] && [ $(( $(date +%s) - VIEWAT )) -ge "$VIEW_TIMEOUT" ]; then
    echo main > "$VIEWFLAG"; sleep 1; continue
  fi
  now=$(date +%H%M)
  if [ "$now" != "$lastmin" ]; then
    lastmin=$now; MINS=$((MINS + 1)); PREPARE=1; PREPQ=""
    date +%s > /tmp/tableclock.alive.$$ && mv /tmp/tableclock.alive.$$ /tmp/tableclock.alive
    watch_over || { for p in $PIDS; do kill "$p" 2>/dev/null; done; exit 1; }      # the watchdog restarts us
    if [ -n "$REDRAW" ]; then REDRAW=""; echo "$VIEW" > "$VIEWFLAG"; VIEW=""; continue; fi
    if [ "$VIEW" != main ]; then
      case "$VIEW" in
        time) draw_view time; refresh;;
        stopwatch|timer) tool_minute;;
        story) if [ $((MINS % FLASH_EVERY)) -eq 0 ]; then draw_view story; refresh flash; else draw_reading; refresh 6 6 1436 142; fi;;
      esac
    elif [ "$(date +%d)" != "$lastday" ] || [ $((MINS % FLASH_EVERY)) -eq 0 ]; then
      lastday=$(date +%d); draw_all; refresh flash
    elif [ "$WEATHER" -nt "$DRAWN" ] || [ "$(stale)" != "$STALE" ]; then
      draw_all; refresh
    else
      draw_time; refresh_time
      if [ "$NEWS" != off ]; then draw_news; refresh_news; fi
      matches_changed && redraw_matches
    fi
  elif [ "$VIEW" = main ] && [ "$WEATHER" -nt "$DRAWN" ]; then
    draw_all; refresh
  elif [ "$VIEW" = main ] && [ "$NEWS" != off ] && [ ! -s "$NEWSSHOWN" ] && [ -s "$NEWSFILE" ]; then   # the first news
    draw_news; refresh_news
  elif [ "$VIEW" = main ] && [ "$MATCHES" != off ] && { [ "$MATCHFILE" -nt "$MDRAWN" ] || [ "$CRICKFILE" -nt "$MDRAWN" ]; }; then
    redraw_matches; PREPARE=1; PREPQ=""
  fi
  # Nothing else to do on the home screen: make the pages ready, one at a time.
  [ -f "$NEWPAGES" ] && { rm -f "$NEWPAGES"; PREPARE=1; PREPQ=""; }
  prepare_next
  [ -f "$VIEWFLAG" ] || nap
done
cleanup
