# Changelog

## Next

- Settings → About credits Unsplash for all the scenery photos.

## 1.5.0

**Foyer Home is open source**, at github.com/arcnorth-ca/foyer-home, under the MIT License.
- Updates come straight from the public releases: the GitHub access token is gone from
  Settings → Updates (a saved one is forgotten).
- Settings → About → **Open source** shows the licenses: Foyer Home's, the font's, the QR
  scanner's and the photo credits.
- Report a problem says where to get help: paste the report into a new issue on GitHub.
- The address example in setup is a generic one.

## 1.4.2

**Why it stopped**
- Settings → About shows how long Foyer Home has been running, and when it last stopped
  unexpectedly: crashed, froze, or was closed by Android to free memory.
- Report a problem now says why it stopped each time in the last 2 weeks (with the memory it was
  using), where it was when it crashed or froze, and its last messages before it did. The
  messages are kept on the tablet so they survive the stop.
- Settings → Tablet says whether Foyer Home is the home screen. As the home screen, Android
  reopens it by itself after a restart, an update or a stop.

**Typing**
- When the keyboard comes up, the box you're typing in moves above it (renaming, Report a
  problem and every other text box), so you can see what you're writing.

## 1.4.1

The v1.4 release was made before 1.4 was merged, so it had none of it. 1.4.1 is the real 1.4:
everything below. Releases now stop with an error if they're made on code that isn't that
version yet.

## 1.4.0

**The clock, on every photo**
- Easier to read: the digits are nearly solid white with a soft iOS-style shadow around them, and
  the five bright photos (meadow, Matterhorn, misty forest, beach, mountain lake) have their skies
  toned down behind the clock. White digits now read on all of them.
- Nothing cuts it off: each photo has its own place for the clock, so the scenery only tucks a
  little into the bottom of the digits (the volcano's peak, the badlands' rock, the lake's
  mountains), as on an iPhone. The misty forest's trees go behind the clock now.
- The date is bigger, bolder and sits right above the time, always under the greeting and the
  pills, never beside them. At Christmas the clock moves down under the lights instead.
- Turned to portrait, the clock fits the screen instead of running off both sides, and stays
  clear of the forecast down the side; the forecast under the time shrinks with it.

**Added**
- **The tablet's battery on the clock**, top right beside the inside temperature, drawn like an iPhone's:
  green with a bolt while charging, red at 20% and under. Settings → Tablet → "Battery on the
  clock" turns it off.

## 1.3.1

The v1.3 release was built from the code before 1.3's features were in, so it had none of them.
1.3.1 is the real 1.3: everything below.

## 1.3.0

**Added**
- **Weather on the background**, from Foyer TV: when Home Assistant's weather says it's raining,
  pouring, stormy, snowing, sleeting or foggy, the clock's scenery shows it too (rain, heavier
  rain, rain with soft lightning flashes, snow, sleet, drifting mist). Settings → Panel turns it
  off and lets you try each one. It doesn't snow twice at Christmas.
- **A PIN.** Settings → PIN: an optional 4-digit PIN, and what asks for it: unlocking doors,
  opening Settings, changing automations (saving, deleting, switching them on and off, running
  them). Locking never asks. After the right PIN, Settings and automations stay open for a
  minute; five wrong tries lock the keypad for 30 seconds.
- **Report a problem** (Settings → About): puts the versions, the tablet, the connection, the
  house's size, the settings and the last messages into a report to send from the tablet's
  share sheet or copy. Tokens and PIN never go in, and a remote Home Assistant address is left out.

**Changed: ready for other houses**
- Lights, thermostats, plugs and locks that aren't in a room in Home Assistant now show, in a
  "No room" room, instead of being left out.
- Houses in °F: thermostat schedules and ideas use °F temperatures (64° and 70°).
- Nothing was hard-coded for one house any more: a water heater switch shows like any other
  (hold it → Hide from panel if you'd rather not have it there).
- Checked with houses that have no floors, no weather, no lock and no Hilo, and with a
  seven-floor house.

## 1.2.0

**Added**
- **Hold any tile for its panel.** It slides in from the side away from the tile, which
  stays lit up while the rest blurs. Two tabs: **Controls** (on and off, brightness, colour,
  the temperature, lock and unlock, rename, hide) and **Automations**.
- **Schedules.** Pick a time, the days, and what happens (lights on to a brightness or off,
  a plug on or off, a thermostat to a temperature, the door locked or unlocked). They're
  saved in Home Assistant as ordinary automations, so they run even when the tablet is off.
  Switch them on and off, run one now, rename, change or delete them. A few ideas for each
  kind of thing are a tap away.
- **⚡ beside a tile's name** when an automation runs it (and on the lock on the clock).
- Automations made in Home Assistant show in the list too, with a switch and Run now
  (they're changed in Home Assistant).
- Hold the lock on the clock for its panel as well.

**Note:** saving automations needs the access token to belong to an administrator in Home
Assistant.

## 1.1.1

**Added**
- Scan the access token instead of pasting it: in setup, **Scan QR code** beside the token box
  opens the camera, and reads the QR code Home Assistant shows when you create a token. It
  connects by itself once the address is filled in. Pick the back camera (point the tablet at
  the QR) or the front one (hold the QR up to the tablet, handy once it's on the wall).
- Settings → Home Assistant → **Scan a new token**, for swapping the token later the same way.

## 1.1.0

**Added**
- Updates itself from GitHub: when a new release is out, a note shows on the clock and
  Settings → Updates downloads it and hands it to Android to install. Checks every 6 hours.
- Hilo challenges: when Hydro-Québec announces one, a banner above the floors says when
  ("Hilo challenge tomorrow, 4–8 PM · Pre-heating from 2 PM"), then changes as it goes:
  pre-heating, the challenge itself ("save energy until 8 PM"), and recovery.
- The forecast on the clock, from Home Assistant's weather: the next 4 days
  (high and low) or the next 5 hours (with the chance of rain or snow). Settings → Panel picks
  which, and where it goes: down the right, down the left, or in a row directly under the time.

**Changed**
- GitHub signs every build with the same key as Foyer TV (once tools/setup-ci.sh has run on
  the Mac), so one version can install over another.

## 1.0.1

**Added**
- A lock badge on the clock screen: green and shut when locked, red and open when unlocked
  (amber while it's moving), with the lock's battery underneath. Tap it to lock or unlock;
  it asks first. With more than one lock, each gets a badge with its name.
- Holidays from Foyer TV: the week around Valentine's Day, St. Patrick's Day, Easter, Halloween,
  Christmas and New Year gets its own greeting and gently moving particles over the scenery
  (snow at Christmas, with coloured lights along the top; confetti and a countdown on New
  Year's Eve). Settings → Panel → Holidays turns them off; Try a holiday now shows one any day.

## 1.0

**Added**
- The clock: Foyer TV's scenery and big clock, a greeting with Home Assistant's weather, the
  temperature inside and lights on, and a glass dock with your floors.
- The controls: a tab per floor, filters (All, Lights, Climate, Plugs, Locks), and a glass card
  per room, shared out so each floor fits the screen.
- Light tiles (tap, slide to dim, hold for colour), thermostat tiles (− / +), plug and lock tiles.
- Hold any tile to rename it or hide it.
- Back to the clock after a while untouched; dims itself at night; the moon button dims it now.
- First-run setup (address and access token) and Settings in Foyer TV's layout.
- Sends the tablet's battery to Home Assistant as `sensor.foyer_home_battery`.
- Full screen, screen always on, and it can be the tablet's home app.
