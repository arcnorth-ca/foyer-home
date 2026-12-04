# Changelog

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
