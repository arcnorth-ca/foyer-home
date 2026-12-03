# Foyer Home

A calm wall panel for **Home Assistant**, in the style of [Foyer TV](https://github.com/arcnorth-ca/Foyer):
the same scenery with the big clock tucked behind the mountains, the same frosted glass, the same
Plus Jakarta Sans. Made for a 10" Android tablet.

![The clock](docs/screenshots/clock.png)
![Main Floor](docs/screenshots/main-floor.png)

## What it does

- **The clock**: when nobody's using it, the panel is Foyer TV's home screen: scenery that changes
  through the day (using Home Assistant's sunrise and sunset), the time and date, a greeting with the
  weather from Home Assistant, how warm it is inside, how many lights are on, and a glass dock with
  your floors.
- **The controls**: touch it and the scenery blurs behind a tab for each floor, filters (All, Lights,
  Climate, Plugs, Locks) and a glass card for each room. Rooms share out the screen so a floor fits
  without scrolling; bigger rooms get more width.
  - Lights: tap to switch, slide a finger across to dim, hold for colour.
  - Thermostats: − and +, sent once you stop tapping.
  - Plugs: tap to switch. Locks: tap, then confirm.
  - Hold any tile to rename it or hide it from the panel.
- **Back to the clock** after 90 seconds untouched (you choose), and **dims itself at night**.
  The moon button dims it right away; a touch brings it back (that first touch only wakes it).
- **Floors and rooms come from Home Assistant** (Settings → Areas, labels & zones), so a new light
  in the kitchen shows up by itself. It leaves out light-strip segments, music modes and the water
  heater on its own; Settings → Hidden items changes that.
- **Battery in Home Assistant**: sends `sensor.foyer_home_battery` every few minutes, for a smart plug
  that keeps the tablet's battery between 20% and 80%.
- **Kiosk**: full screen, screen always on, and it can be the tablet's home app so it's always there.
- **Forecast** down the right of the clock (next days or next hours), from Home Assistant's weather.
- **Hilo challenges**: a banner above the floors when Hydro-Québec announces one, from the
  [Hilo integration](https://github.com/dvd-dev/hilo) (`sensor.defi_hilo`).
- **Updates itself** from this repo's GitHub releases (Settings → Updates). While the repo is private,
  it needs a read-only GitHub token (fine-grained, Contents: read, this repo only).

## Setting up the tablet

1. Install `FoyerHome.apk` (from the latest build's downloads).
2. Open it, tap **Let's start**, type Home Assistant's address (`http://192.168.2.x:8123`) and paste a
   long-lived access token (your profile in Home Assistant → Security → Long-lived access tokens).
3. Hold the gear → Settings → Tablet → **Make Foyer Home the home screen**, and pick Foyer Home.

Give your floors a **level** in Home Assistant (Up Stairs 1, Main Floor 0, Basement -1, Sub Basement -2)
so the tabs go top to bottom.

## Signing (once)

Run `bash tools/setup-ci.sh` on the Mac that has `~/.leclair-signing` (Foyer TV's key). It gives
GitHub the key, so every build is signed the same way and one version can install over another.
Until then each build gets a throwaway test key; a tablet with one of those needs the app
uninstalled once before a properly signed build goes on.

## How it's built

Flutter with no packages (like Foyer TV): Home Assistant over its WebSocket API with `dart:io`, and one
method channel to `MainActivity.kt` for settings, battery, brightness and the home-app screen.
Every push to GitHub makes the Android project, checks the code, draws the screenshots
(`test/screenshots_test.dart`) and builds `FoyerHome.apk`; both are downloads on the run's page.
Publishing a release on GitHub builds it too and attaches `FoyerHome.apk` to the release (the tag `v1.2` makes version 1.2).

| File | What's in it |
| --- | --- |
| `lib/ha.dart` | the Home Assistant connection, floors, rooms, tiles and actions |
| `lib/home.dart` | the clock face and the controls |
| `lib/tiles.dart` | the tiles, and the hold-for-more card |
| `lib/scenes.dart` | Foyer TV's photo scenery and big clock |
| `lib/setup.dart`, `lib/settings.dart` | first run and Settings |
| `lib/store.dart` | saved settings and the Android bits |

Scenery photos come from Foyer TV (Christian Joudrey, John Fowler and Jonny Gios on Unsplash).
Font: Plus Jakarta Sans (SIL Open Font License, `fonts/OFL.txt`).
