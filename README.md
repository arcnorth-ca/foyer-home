# Foyer Home

A calm wall panel for **[Home Assistant](https://www.home-assistant.io)**, for an Android tablet.
When nobody's using it, it's a clock on a photo, with the time tucked behind the mountains like an
iPhone's lock screen. Touch it and your house is there: a tab per floor, a card per room.

It's the sister app of [Foyer TV](https://github.com/arcnorth-ca/Foyer), and has the same scenery,
frosted glass and Plus Jakarta Sans.

**Website: [foyerhome.arcnorth.ca](https://foyerhome.arcnorth.ca)**

![The clock](docs/screenshots/clock.jpg)

| | |
| --- | --- |
| ![A floor's rooms](docs/screenshots/main-floor.jpg) | ![Hold a tile for its panel](docs/screenshots/panel-controls.jpg) |
| ![Schedules](docs/screenshots/panel-schedule.jpg) | ![Settings](docs/screenshots/settings.jpg) |

## What it does

**The clock**
- Scenery that changes through the day, following your sunrise and sunset in Home Assistant, with
  the big clock placed on each photo so the scenery only tucks a little into the digits.
- A greeting with the weather and the forecast, the temperature inside, how many lights are on,
  the tablet's battery, and a glass dock with your floors.
- The weather on the scenery: rain, storms, snow, sleet and mist when it's doing that outside.
- A badge for each lock: green when locked, red when unlocked, with its battery. Tap to lock.
- Holidays: Valentine's Day, St. Patrick's Day, Easter, Halloween, Christmas and New Year.
- Dims itself at night, and works in landscape and portrait.

**The controls**
- A tab per floor, filters (All, Lights, Climate, Plugs, Locks) and a glass card per room, shared
  out so a floor fits the screen without scrolling.
- Lights: tap to switch, slide to dim, hold for colour. Thermostats: − and +. Plugs, and locks
  (tap, then confirm).
- Hold any tile for its panel: its controls, rename or hide it, and **schedules** (lights on at
  7:00 on weekdays, the door locked at 11 PM…). Schedules are saved in Home Assistant as ordinary
  automations, so they run even when the tablet is off.
- Floors, rooms and devices come from Home Assistant, so a new light shows up by itself.

**For a tablet on the wall**
- Full screen, always on, back to the clock after a while untouched, and it can be the tablet's
  home screen so it's always what's showing.
- An optional PIN for unlocking doors, opening Settings and changing automations.
- Updates itself from this repo's releases.
- Settings → About → Report a problem puts together what's needed to sort out a problem (versions,
  the connection, why it last stopped), without your token or address.
- Optional extras: the tablet's battery sent to Home Assistant (`sensor.foyer_home_battery`, for a
  smart plug that keeps it between 20% and 80%), and Hydro-Québec
  [Hilo](https://github.com/dvd-dev/hilo) challenges as a banner.

## What you need

- An **Android tablet**, Android 8 or newer. It's made for a 10" one, but any size works.
- **Home Assistant**, on your network or reachable from it.
- A **long-lived access token**: in Home Assistant, click your name (bottom left) → Security →
  Long-lived access tokens → Create token. To save schedules from the panel, the token needs to
  belong to an administrator.

## Install

1. On the tablet, open the [latest release](https://github.com/arcnorth-ca/foyer-home/releases/latest)
   and download **FoyerHome.apk**. Open it, and let the browser install apps when Android asks.
2. Open Foyer Home, tap **Let's start**, and type Home Assistant's address, like
   `http://192.168.1.10:8123` (the same one you use in a browser at home).
3. Paste the access token, or tap **Scan QR code** and scan the one Home Assistant shows when you
   create the token.
4. Hold the gear → Settings → Tablet → **Make Foyer Home the home screen**, and pick Foyer Home.
   Android then brings it back by itself after a restart, an update or a crash.

After that, it updates itself: a note shows on the clock when there's a new version, and
Settings → Updates installs it.

### Make the most of it in Home Assistant

- **Floors**: Settings → Areas, labels & zones → Floors. Give each a **level** (Upstairs 1,
  Main floor 0, Basement −1) so the tabs go top to bottom. Without floors, it shows one tab.
- **Areas**: put each light, thermostat, plug and lock in an area. Anything without one shows in a
  "No room" room.
- **Weather**: any weather integration gives the greeting, the forecast and the weather on the scenery.

## Privacy

Foyer Home talks to two places: **your Home Assistant**, and **GitHub**, to check for new versions
every 6 hours (no account, nothing about you or your house is sent). Your address and token stay on
the tablet. Nothing is collected, and a problem report is only sent if you send it yourself.

## Problems?

- **Can't connect**: check the address in a browser on the tablet first. Use `http://` unless
  Home Assistant has a certificate, and include the port (`:8123`).
- **Something's off**: Settings → About → **Report a problem**, then **Copy**, and paste it into a
  [new issue](https://github.com/arcnorth-ca/foyer-home/issues/new/choose) with what you saw.
  It leaves out your token and any remote address.

## Building it yourself

Foyer Home is Flutter with no packages: it talks to Home Assistant over its WebSocket API with
`dart:io`, and to Android through one method channel (`MainActivity.kt`). The repo holds only the
app's own files; the Android project is made fresh by `flutter create` on each build.

```sh
flutter create --platforms=android --org com.leclair --project-name foyer_home build_android
rm -rf build_android/lib build_android/test
cp -R lib test pubspec.yaml analysis_options.yaml fonts scenes licenses build_android/
cp -R android/. build_android/android/
python3 tools/patch_android.py build_android
cd build_android && flutter test && flutter build apk --release
```

GitHub does the same on every push ([`.github/workflows/build.yml`](.github/workflows/build.yml)):
it checks the code, runs the tests, draws the screenshots (`test/screenshots_test.dart`, kept on
the `screenshots` branch) and builds `FoyerHome.apk`. Publishing a release builds it too and attaches
the APK; the tag (`v1.5.0`) must match `VERSION`.

Releases are signed with the project's key, which only lives in this repo's secrets. A fork builds
with a test key, so its APK can't update an installed release (uninstall that first). To sign
your own builds the same way every time, see [`tools/setup-ci.sh`](tools/setup-ci.sh).

| File | What's in it |
| --- | --- |
| `lib/ha.dart` | the Home Assistant connection: floors, rooms, tiles, actions, automations |
| `lib/home.dart` | the clock face and the controls |
| `lib/scenes.dart` | the scenery and the big clock |
| `lib/tiles.dart`, `lib/panel.dart` | the tiles, and the panel you get by holding one |
| `lib/automations.dart` | schedules, saved as Home Assistant automations |
| `lib/settings.dart`, `lib/setup.dart` | Settings and the first-run setup |
| `lib/update.dart` | updates from GitHub releases |
| `lib/report.dart`, `lib/stops.dart` | Report a problem, and why the app last stopped |
| `site-src/`, `tools/build_site.py` | the website, foyerhome.arcnorth.ca (`.github/workflows/site.yml` publishes it) |
| `android/` | the Android side (`MainActivity.kt`) and the manifest |

## Credits and license

Foyer Home is under the [MIT License](LICENSE).

- Font: [Plus Jakarta Sans](https://github.com/tokotype/PlusJakartaSans), SIL Open Font License
  ([`fonts/OFL.txt`](fonts/OFL.txt)).
- Scenery: from Foyer TV, all photos from [Unsplash](https://unsplash.com/license) (the palm beach,
  starry badlands and mountain lake by Christian Joudrey, John Fowler and Jonny Gios).
- QR code scanner: [ZXing Android Embedded](https://github.com/journeyapps/zxing-android-embedded),
  Apache License 2.0 ([`licenses/`](licenses)).

Foyer Home isn't made by or affiliated with Home Assistant or Nabu Casa.
