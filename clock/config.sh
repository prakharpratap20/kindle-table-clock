# Table Clock settings. Edit these, then restart the clock (or the Kindle).

# Time zone, in POSIX format (the Kindle's shell doesn't read zone names).
#   India: "IST-5:30"   UK: "GMT0BST,M3.5.0/1,M10.5.0"   UTC: "UTC0"
#   US Eastern: "EST5EDT,M3.2.0,M11.1.0"   US Pacific: "PST8PDT,M3.2.0,M11.1.0"
#   Central Europe: "CET-1CEST,M3.5.0,M10.5.0/3"
TZ="GMT0BST,M3.5.0/1,M10.5.0"

# Weather location: latitude and longitude, e.g. from a map app.
LAT=51.51; LON=-0.13

# Air quality line: india (CPCB scale, from 24 h PM2.5/PM10 averages),
# us (US EPA AQI), or off.
AQI_SCALE=us

# 1 = 24-hour clock, 0 = 12-hour clock with AM/PM.
H24=0

# First day of the week on the calendar: sun or mon.
WEEK_START=sun

# The middle card in landscape: aqi (air quality) or countdown (days until a day
# you pick: tap the card to choose it on a calendar).
MIDDLE_CARD=aqi

# Holidays: a dot under each one on the calendar, and a line for the next one.
# The name of a list in the holidays folder (india), or off.
HOLIDAYS=off

# Press and hold anywhere for this many ms to rotate the screen; 0 turns it off
# and keeps the current rotation.
LONGPRESS=900
