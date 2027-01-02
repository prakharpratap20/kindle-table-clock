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

# The middle card: aqi (air quality) or countdown (days until a day
# you pick: tap the card to choose it on a calendar).
MIDDLE_CARD=aqi

# Football: the next two matches of a league, under the calendar, which then shows only
# this week (tap it for the month). eng.1 = Premier League, esp.1 = La Liga,
# ita.1 = Serie A, ger.1 = Bundesliga, ind.1 = Indian Super League,
# uefa.champions = Champions League, fifa.world = World Cup; or off. Several are fine, most important first:
# MATCHES="uefa.champions eng.1" shows Champions League matches first when both are on.
MATCHES=off

# Cricket: one team's matches among those above, with its live score (needs MATCHES). The number is
# the team's at ESPNcricinfo: 6 = India, 1812 = India Women, 2 = Australia, 1 = England; or off.
CRICKET=off

# News: a headline under the date, in place of the calendar (tap the date for that), and
# another one every minute. Tap a headline for its summary. Sources:
# toi = Times of India, bbc = BBC India, bbcworld = BBC World, hindu = The Hindu,
# ie = Indian Express, football = BBC Football, cricket = the Indian cricket team (ESPNcricinfo);
# or off. Several take turns: NEWS="toi bbc football cricket".
NEWS=off

# Holidays: a dot under each one on the calendar, and a line for the next one.
# The name of a list in the holidays folder (india), or off.
HOLIDAYS=off

# Battery: the most it is charged to, in percent (60 to 90), or off. A battery that is always at
# 100% wears out sooner. At the limit the Kindle runs from the cable and the battery rests; 5%
# lower it is charged again. Only for Kindles with a MAX77696 charger, such as the Paperwhite 3.
CHARGE_LIMIT=off
