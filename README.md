# Kindle Table Clock

Turn an old Kindle into an always-on e-ink desk clock: a big clock, the date, the
current weather, air quality, and a month calendar. It starts by itself when the
Kindle boots, sits on its long side (landscape), and needs no app or account.

<p align="center">
  <img src="screenshots/landscape.png" width="500" alt="The clock: time, date and calendar on the left, weather and air quality on the right">
</p>
<p align="center">
  <img src="screenshots/view-weather.png" width="400" alt="Full-screen weather view, opened by tapping the weather card">
  <br><sub>Tap the weather card for the full-screen view</sub>
</p>

- **Clock**: large digits, 12-hour (with AM/PM) or 24-hour.
- **Weather**: temperature, conditions (with a symbol), today's high/low and humidity
  (or from which hour rain is likely in the next 12), from
  [Open-Meteo](https://open-meteo.com) (free, no API key).
- **Air quality**: AQI on the US (EPA) or Indian (CPCB) scale, plus PM2.5.
- **Calendar**: the current month with today highlighted.
- **Holidays** (optional): a dot under each public holiday and a line for the next
  one ("Diwali · Fri 29 Oct · in 5 days"). An Indian list is included; any list is
  a plain text file.
- **Countdown** (optional): set `MIDDLE_CARD=countdown` to swap the air
  quality card for the days left until a day you choose. Tap the card, then "Change the day", to pick it
  on a calendar (arrows step through the months, the month's name shows the whole year); it is remembered across restarts.
- **Tap a section** to see it full screen with more detail: the time
  (week, day of the year, sunrise and sunset, with a stopwatch and a timer), a month with holiday names (arrows step through the months), the
  weather (next 12 hours and 3 days), air quality (both pollutants and a 24-hour
  chart) or the upcoming holidays. Any tap goes back; the other views also go back by
  themselves after 45 seconds, while the big clock stays until you tap.
- **Stopwatch and timer**: tabs on the page of the time. Both keep counting when you leave the page, and a
  timer and a running stopwatch also show beside the date. Kindles have no speaker: when the timer ends, the whole screen
  flashes black and white until you tap it.
- Press the **power button** to exit back to the normal Kindle (three quick taps on Kindles where the
  clock can't find the power button).
- **Watchdogs**: a crashed or frozen clock is restarted within minutes, and an update that keeps
  failing is replaced by the last version that worked. The clock also repairs smaller things by itself
  (a stuck background job, a wrong time, a turned screen), and says so in the news section when it
  needs you: the battery is low, or there has been no internet for an hour.
- Starts automatically at boot. The screen only redraws what changed: the time once a
  minute, the weather only when a value changes, with a full refresh every 30 minutes to
  clear e-ink ghosting.

> **Tested on:** Kindle Paperwhite 3 (7th gen, 2015), firmware 5.16.2.1.1.
> The layout is sized for 1072×1448 screens (Paperwhite 3/4, Voyage, Oasis 1). Other
> jailbroken touch Kindles should run it, but the layout may need adjusting
> (see [Changing the layout](#changing-the-layout)).

## What you need

- A Kindle that **can be jailbroken**. Check with the
  [KindleModding jailbreak wizard](https://kindlemodding.org/jailbreak-wizard.html).
  Firmware matters: if your Kindle has updated past what the jailbreaks support, this
  won't work.
- A **USB data cable** for your Kindle (some cables only charge).
- A computer (Mac, Windows or Linux).
- Wi-Fi, if you want weather and air quality.

> ⚠️ Jailbreaking is done at your own risk and may void your warranty. Back up anything
> you want to keep from the Kindle first. This project isn't affiliated with Amazon.

## Setup

### 1. Stop the Kindle from updating

Turn on **airplane mode** on the Kindle now, and keep it on until step 4. An automatic
firmware update can close the jailbreak.

### 2. Jailbreak the Kindle

Follow the jailbreak the wizard recommends for your model and firmware. For most recent
firmware that is **WinterBreak**:
[kindlemodding.org/jailbreaking/WinterBreak](https://kindlemodding.org/jailbreaking/WinterBreak/).
When it's done, your library has a document called `JAILBROKEN`.

WinterBreak installs the *hotfix* (which keeps the jailbreak alive across reboots) for
you. If you used a different jailbreak, install the hotfix as its guide says.

### 3. Install KUAL (the app launcher)

1. Download [PEKI.zip](https://github.com/KindleTweaks/PEKI/releases/latest/download/PEKI.zip)
   and unzip it.
2. Connect the Kindle by USB and copy `KUAL.sh` and `KUAL.jar` into its `documents`
   folder.
3. Eject the Kindle. A book called **KUAL** appears in your library.

### 4. Block firmware updates (recommended)

The clock needs Wi-Fi for weather, and a firmware update over Wi-Fi could undo the
jailbreak. With the Kindle connected by USB, create an **empty folder** named exactly
`update.bin.tmp.partial` in the Kindle's top-level folder. The Kindle saves updates
under that name, so the folder stops the download. The clock also stops the Kindle's
update service while it runs.

Now you can turn airplane mode off and connect to Wi-Fi.

### 5. Install the clock

1. Download this repository (**Code → Download ZIP**) and unzip it.
2. Open `clock/config.sh` in a text editor and set:
   - `TZ`, your time zone in POSIX format (examples are in the file; India is
     `IST-5:30`)
   - `LAT` and `LON`, your location for the weather (from any map app)
   - `AQI_SCALE`: `us`, `india` or `off`
   - `H24`: `1` for a 24-hour clock
   - `HOLIDAYS`: `india` to show Indian public holidays, or `off`. Lists live in
     `clock/holidays/` (one `YYYY-MM-DD Name` per line), so you can add your own
     dates or a list for another country, e.g. `holidays/uk.txt` with `HOLIDAYS=uk`.
     The Indian list holds the central government's gazetted holidays and needs a
     new year's dates once a year; the clock says when it has run out.
3. With the Kindle connected by USB, create a folder called `extensions` in its
   top-level folder (if there isn't one), and copy the whole `clock` folder into it,
   so you have `extensions/clock/bin`, `extensions/clock/fonts` and so on.
4. Eject the Kindle. After the clock first starts, a **Table Clock** item appears in
   the Library (WinterBreak shows `.sh` files in `documents` as Library items); tap
   it to start the clock without KUAL.

### 6. Start it

Open **KUAL → Table Clock**:

- **Start clock now** shows the clock straight away.
- **Start clock automatically at boot: ON** makes it start by itself every time the
  Kindle turns on (about 2 minutes after boot, once the Kindle has finished loading).
  **OFF** undoes this.

The battery level is beside the date, with a bolt in it while it is being charged.
Keep the Kindle **plugged into a charger**. The clock keeps it awake, so the battery
lasts about a day without power.

A battery that is always at 100% wears out sooner. `CHARGE_LIMIT=80` in `config.sh` keeps it between
75% and 80% while the Kindle stays plugged in (tested on a Paperwhite 3; it needs a MAX77696 charger).

## Using it

| To… | Do this |
|---|---|
| See more about a section | Tap it. Tap again anywhere to go back |
| Exit to the normal Kindle | Press the power button (on Kindles where the clock can't read it: tap three times, about a second apart) |
| Get the clock back | Tap **Table Clock** in the Library, or restart the Kindle (if autostart is on), or KUAL → Table Clock → Start |

## Troubleshooting

- **Something went wrong and the screen is stuck:** hold the power button for about
  40 seconds to force a restart.
- **The clock keeps starting and you can't get in:** connect the Kindle by USB and
  create an empty file called `NOCLOCK` in its top-level folder, then restart. The clock
  won't autostart while that file exists.
- **Weather says "Weather needs Wi-Fi":** turn airplane mode off and connect to Wi-Fi.
  The clock tries again within a few minutes.
- **Weather says "Updated 3 h ago":** no weather has arrived for over an hour. After
  three failed tries the clock turns Wi-Fi off and on, then again about once an hour
  (never in airplane mode, or while the router still answers).
- **Anything else:** connect by USB and look at `extensions/clock/clock.log`. It logs
  start-up, weather updates and every touch.

Plugging into a computer while the clock is running freezes the time until you unplug;
the clock carries on afterwards.

## Uninstalling

KUAL → Table Clock → **Start clock automatically at boot: OFF**, then delete
`extensions/clock` from the Kindle.

## How it works

- `clock/bin/start.sh` copies the clock into RAM (`/tmp/tableclock`) and starts it,
  detached from KUAL.
- `clock/bin/clock.sh` waits for the Kindle to finish booting, stops the Kindle's own
  interface (`stop lab126_gui`), keeps the screen awake, and draws everything with
  [FBInk](https://github.com/NiLuJe/FBInk) (installed by the jailbreak in
  `/mnt/us/libkh/bin/fbink`). On exit it starts the Kindle interface again.
- Touch is read directly from the touchscreen's input device (`/dev/input/event*`).
- The screen is turned to landscape through `/sys/class/graphics/fb0/rotate`, and back
  upright on exit.
- Weather and air quality come from Open-Meteo over plain HTTP, which avoids TLS
  problems with the Kindle's old certificates. The Indian AQI is computed on the
  Kindle from 24-hour PM2.5 and PM10 averages using the CPCB breakpoints.
- `clock/bin/watchdog.sh` (started by `start.sh`) checks twice a minute that the clock
  is running and has written its heartbeat (`/tmp/tableclock.alive`) in the last 3 minutes,
  and restarts it if not. A version that ran well for 10 minutes is copied to
  `extensions/clock/good`; after 3 failures in 30 minutes of another version, that copy comes
  back. After more than 5 restarts in 30 minutes it starts the Kindle UI and stops. Its log,
  with the last lines of the clock before each restart, is `extensions/clock/watchdog.log`.
- Once a minute the clock looks after the rest (`watch_over` in `clock.sh`): it starts
  background loops again that died or hang, and the watchdog itself; stops the Kindle UI if it
  came back; turns the screen back; and restarts if drawing fails. Once an hour it compares its
  time with two web servers, corrects it if both say it is 3 seconds off or more, and logs a line
  about its health (battery, memory, internet, storage).
- `CHARGE_LIMIT` (`limit_charge` in `clock.sh`) uses the charger driver's controls in
  `/sys/devices/system/wario_charger`: charging, powered by the cable with the battery at rest, or powered
  by the battery (to come down from 100%). Charging goes back to normal when the clock exits, when
  the watchdog gives up or goes back to another version, and when the battery is below 50%.
- Drawing a page takes up to 2 seconds, so the clock keeps pictures of the pages in memory (`open_page`,
  `prepare_page` and `show_home` in `clock.sh`): they are made while the home screen is shown, and made again
  when something on them changes. A tap counts when the finger lands, and wakes the main
  loop through a pipe (`nap`). Pages change without the black flash of e-ink, except every sixth time (`PAGE_FLASH_EVERY`).
- Autostart is an Upstart job (`clock/bin/tableclock.conf`) that the KUAL menu copies
  into `/etc/upstart`.

## News (optional)

Set `NEWS="toi bbc"` in `config.sh` (the sources are listed there) to show a headline
across the bottom, and another one every minute. Add `football` and `cricket` (the Indian team)
for sports news. Tap a headline to read its summary in large text; the other stories follow, 15 seconds each (`SLIDE_EVERY`), and after one round, or a tap, the clock comes back. Also, tap the date for the calendar. The news is fetched every 30 minutes, straight from the
sources' public RSS feeds (over HTTPS, so the Kindle's `curl` must support it).

## Football matches (optional)

Set `MATCHES=eng.1` (Premier League; other leagues are listed in `config.sh`) to show the
league's next two matches in the Kindle's time zone, from ESPN's public feed. The
calendar then shows only this week; tap it for the whole month. In the last hour before a
match a label counts down the minutes. During a match the score is checked every minute and shown with a LIVE
badge, the minute and each team's latest scorer (possession at 0-0); with more
than two at once, the ones shown change every minute. The result stays for about
4 hours (6 hours after the start), but gives way as soon as another match is on. It takes one of
the two places; several results take turns every minute.

Several leagues work too, most important first: with `MATCHES="uefa.champions eng.1"`,
Champions League matches come first when both are on, or start, at the same time.

Tap a match for its page: the teams' season and last meetings before it, then the
score, a timeline with the goals and red cards, and four statistics, updated every minute. "All matches" there shows the next eight, and "League table" opens the whole table and the league's next five matches (behind a place: black = Champions League, a line = Europa League, grey = relegation).

Set `CRICKET=6` for India's cricket matches too (other teams are in `config.sh`), from ESPNcricinfo's public
feed. They come in order with the football; while one is on, and for an hour after it, it has one of the two
places: the team that bats with its score and overs, and the runs it still needs. Its page shows who bats and bowls,
the run rate, and what is left. `tools/make_team_logos.py cricket` downloads the flags.

To show the league's symbol beside the time of a match, run
`tools/make_league_logo.py logo.png eng.1` on a PNG with a transparent background and
publish (see below). Logos are trademarks, so none are included; yours stays in
`device/logos/`, outside git. `tools/make_team_logos.py eng.1` does the same for the crests
of a league's teams, shown on either side of a match.

## Updating over Wi-Fi (optional)

After the first install you can send changes from a computer instead of copying them
over USB. The Kindle asks the computer for updates once a minute; nothing on the
Kindle listens for connections.

1. On the computer, make a folder called `device` next to `clock` (git ignores it) and
   put your settings in `device/config.sh`, as in `clock/config.sh`, plus:
   ```sh
   SYNC_HOST="192.168.1.20:8765"   # this computer's address on your Wi-Fi, and a port
   SYNC_KEY="..."                  # a long random string, e.g. from: openssl rand -hex 24
   ```
   If the computer's address changes later, the Kindle finds it again by itself: after
   three missed checks it asks every address on its network (x.x.x.1 to 254), and
   again about every ten minutes until the computer answers.
2. Copy that file to the Kindle once over USB, as `extensions/clock/config.sh`, and
   start the clock.
3. To send an update, run `tools/sync-server.py` (Python 3, nothing to install). It
   packs `clock/` plus `device/config.sh` and serves the result; within a minute the
   Kindle downloads it, checks it was signed with `SYNC_KEY` and that `clock.sh` has no
   syntax errors, installs it and restarts the clock. Run it again to publish again.

   On a Mac, `tools/sync-server.py --install` keeps a server running in the background,
   from login (`--uninstall` removes it). It serves only what you last published, so
   run `tools/sync-server.py` when your changes are ready.
4. The Kindle's log arrives in `device/clock.log`, and `device/last-seen` shows when
   it last checked in.
5. For one-off maintenance, put a shell script in `device/once.sh`: it is sent with
   the next update and runs once, as root, when the clock restarts; its output goes to
   the log. It runs again only if its contents change.

Keep the Kindle's Wi-Fi on (the weather needs it anyway). If the computer is off,
the clock just carries on.

## Changing the layout

You can preview the layout on a computer, without a Kindle:

```sh
pip install pillow
tools/preview.sh clock.png
```

This runs the real `clock.sh` with a stand-in for FBInk that records every drawing call,
then draws them with Pillow. Sizes and positions are in the `layout()` function of
`clock/bin/clock.sh`. The dates are sized to fit months of 4, 5 or 6 calendar rows. If you change the calendar's text size, regenerate the "today" highlight images
with `python3 tools/make_today_images.py`.

## Tests

```sh
python3 -m unittest discover tests      # about a minute; Python 3 only, no Kindle needed
```

They run the real scripts in a temporary folder with stand-ins for the Kindle's tools
(`tests/harness.py`): time, calendar, holidays, weather, air quality, countdown, views,
touch, Wi-Fi reconnect, updates over Wi-Fi, start-up and the watchdog.

## Credits

- Jailbreak: [WinterBreak](https://github.com/KindleModding/WinterBreak) and the
  [KindleModding](https://kindlemodding.org) community.
- Drawing: [FBInk](https://github.com/NiLuJe/FBInk) by NiLuJe.
- Launcher: KUAL, packaged by [PEKI](https://github.com/KindleTweaks/PEKI).
- Weather and air-quality data: [Open-Meteo](https://open-meteo.com)
  ([CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)).
- Fonts: [Bebas Neue](https://github.com/dharmatype/Bebas-Neue) and
  [Outfit](https://github.com/Outfitio/Outfit-Fonts), both under the
  SIL Open Font License (licence texts in `clock/fonts`). The Outfit files here are
  static Regular, Medium and SemiBold instances of the variable font.
- Most holiday symbols are from [Noto Emoji and Noto Sans Symbols](https://github.com/google/fonts), also under the
  SIL Open Font License.

## License

The code is under the [MIT License](LICENSE). The fonts keep their own licence (OFL 1.1).
