// The panel. Two faces over the same scenery:
//   the clock (Foyer TV's home: big clock behind the mountains, a greeting with the weather,
//   and a glass dock with your floors), and
//   the controls (floor tabs, filters, and a glass card per room), shown when you touch it.
// Untouched for a while, it goes back to the clock; at night the clock dims itself.
import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'glass.dart';
import 'ha.dart';
import 'panel.dart';
import 'pin.dart';
import 'scenes.dart';
import 'seasons.dart';
import 'settings.dart';
import 'stops.dart';
import 'store.dart';
import 'tiles.dart';
import 'weatherfx.dart';
import 'update.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.prefs, required this.ha, this.startWithControls = false, this.floorId});
  final Prefs prefs;
  final HaClient ha;

  /// For screenshots: open straight onto the controls of [floorId].
  final bool startWithControls;
  final String? floorId;
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  bool _controls = false;
  String? _floorId;
  Kind? _filter;
  Timer? _idle, _minute, _battery, _firstBattery, _batteryLook;
  bool _dimmed = false;
  bool _sleep = false; // the moon button: dim until touched
  DateTime _awakeUntil = DateTime.now();
  int _batLevel = -2;
  bool _batCharging = false;
  DateTime _batSent = DateTime(2000);

  Prefs get p => widget.prefs;
  HaClient get ha => widget.ha;

  @override
  void initState() {
    super.initState();
    _controls = widget.startWithControls;
    _floorId = widget.floorId;
    WidgetsBinding.instance.addObserver(this);
    _minute = Timer.periodic(const Duration(seconds: 30), (_) => _applyDim());
    _battery = Timer.periodic(const Duration(minutes: 2), (_) => _sendBattery());
    _firstBattery = Timer(const Duration(seconds: 8), _sendBattery);
    // the battery on the clock: read now, then every minute (plugging in shows within a minute)
    _readBattery();
    _batteryLook = Timer.periodic(const Duration(minutes: 1), (_) => _readBattery());
    _awakeUntil = DateTime.now().add(const Duration(minutes: 1));
    kTouched.addListener(_touchedOver);
  }

  /// A touch on the item panel (it sits over this screen): keep the controls up.
  void _touchedOver() {
    if (!_dimmed) _touched();
  }

  @override
  void dispose() {
    kTouched.removeListener(_touchedOver);
    WidgetsBinding.instance.removeObserver(this);
    for (final t in [_idle, _minute, _battery, _firstBattery, _batteryLook]) {
      t?.cancel();
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ha.retryNow();
      _readBattery();
      checkHome();
      _touched();
    }
  }

  // ------------------------------------------------------------ touch, idle and night

  void _touched() {
    _idle?.cancel();
    if (_controls && p.idleSecs > 0) _idle = Timer(Duration(seconds: p.idleSecs), _toClock);
    final stay = Duration(seconds: p.idleSecs > 0 ? p.idleSecs : 120);
    _awakeUntil = DateTime.now().add(stay);
    _sleep = false;
    _applyDim();
  }

  void _applyDim() {
    if (!mounted) return;
    final now = DateTime.now();
    final want = _sleep || (!_controls && p.isDimTime(now) && now.isAfter(_awakeUntil));
    if (want == _dimmed) return;
    setBrightness(want ? (p.dimLevel / 100).clamp(0.01, 1.0).toDouble() : null);
    setState(() => _dimmed = want);
  }

  void _toClock() {
    if (!mounted) return;
    setState(() {
      _controls = false;
      _filter = null;
    });
    _applyDim();
  }

  void _open(String? floorId) {
    setState(() {
      _controls = true;
      _floorId = floorId ?? _floorId;
      _filter = null;
    });
    _touched();
  }

  void _sleepNow() {
    _sleep = true;
    _awakeUntil = DateTime.now();
    _applyDim();
  }

  Future<void> _readBattery() async {
    final (lvl, ch) = await batteryNow();
    if (lvl >= 0) kBattery.value = (lvl, ch);
  }

  Future<void> _sendBattery() async {
    if (!p.reportBattery || !p.configured) return;
    final (lvl, ch) = await batteryNow();
    if (lvl < 0) return;
    kBattery.value = (lvl, ch);
    final now = DateTime.now();
    if (lvl == _batLevel && ch == _batCharging && now.difference(_batSent).inMinutes < 10) return;
    _batLevel = lvl;
    _batCharging = ch;
    _batSent = now;
    await ha.reportBattery(lvl, ch);
  }

  Future<void> _openSettings([int topic = 0]) async {
    if (!await checkPin(context, p, PinFor.settings) || !mounted) return;
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => SettingsScreen(prefs: p, ha: ha, topic: topic)));
  }

  // ------------------------------------------------------------ which floor

  FloorView? _pick(List<FloorView> fs) {
    if (fs.isEmpty) return null;
    for (final f in fs) {
      if (f.floor.id == _floorId) return f;
    }
    return startFloor(fs, p);
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: Listenable.merge([p, ha, kSeasonPreview, kUpdate, kWeatherPreview, kBattery]),
        builder: (context, _) {
          final house = ha.house();
          final floor = _pick(house);
          final season = activeSeason(p);
          return Scaffold(
            backgroundColor: Colors.black,
            resizeToAvoidBottomInset: false,
            body: Listener(
            behavior: HitTestBehavior.translucent,
            onPointerDown: (_) {
              if (!_dimmed) _touched();
            },
            child: Stack(fit: StackFit.expand, children: [
              // the scenery: sharp behind the clock, blurred and darker behind the controls
              TweenAnimationBuilder<double>(
                tween: Tween(end: _controls ? 1 : 0),
                duration: const Duration(milliseconds: 450),
                curve: Curves.easeOut,
                builder: (context, t, child) => Stack(fit: StackFit.expand, children: [
                  ImageFiltered(
                    enabled: t > 0.01,
                    imageFilter: ui.ImageFilter.blur(sigmaX: 26 * t, sigmaY: 26 * t, tileMode: TileMode.clamp),
                    child: child,
                  ),
                  IgnorePointer(child: ColoredBox(color: Color.fromARGB((140 * t).round(), 6, 8, 20))),
                ]),
                child: SceneView(
                  which: p.scene,
                  clock: !_controls,
                  clock24: p.clock24,
                  sun: ha.sun,
                  // the date starts under the greeting and the pills (lower at Christmas, under
                  // the lights), and the digits stay clear of the forecast down the side
                  topClear: MediaQuery.paddingOf(context).top + 24 + (season == Season.christmas ? 58 : 0) + 52,
                  sideClear: MediaQuery.paddingOf(context).horizontal / 2 +
                      (p.forecastSide != 'under' && forecastNow(ha).isNotEmpty ? 36 + 92 + 16 : 36),
                  below: p.forecastSide == 'under' && forecastNow(ha).isNotEmpty
                      ? ForecastRow(items: forecastNow(ha), hourly: p.forecast == 'hourly', h24: p.clock24)
                      : null,
                ),
              ),
              // the weather outside over the scenery on the clock: rain, snow, fog… (Christmas
              // already snows, so it doesn't snow twice)
              Builder(builder: (context) {
                var fx = activeFx(p, ha);
                if (fx == FxKind.snow && season == Season.christmas && kWeatherPreview.value == null) fx = FxKind.none;
                return TickerMode(
                  enabled: !_controls,
                  child: AnimatedOpacity(
                    opacity: _controls ? 0 : 1,
                    duration: const Duration(milliseconds: 350),
                    child: WeatherFx(kind: fx),
                  ),
                );
              }),
              // holiday snow, lights, hearts… over the scenery on the clock (paused behind the controls)
              if (season != Season.none)
                TickerMode(
                  enabled: !_controls,
                  child: IgnorePointer(
                    child: AnimatedOpacity(
                      opacity: _controls ? 0 : 1,
                      duration: const Duration(milliseconds: 350),
                      child: SeasonLayer(season: season),
                    ),
                  ),
                ),
              IgnorePointer(
                ignoring: _controls,
                child: AnimatedOpacity(
                  opacity: _controls ? 0 : 1,
                  duration: const Duration(milliseconds: 350),
                  child: _Clockface(
                    house: house,
                    ha: ha,
                    season: season,
                    onFloor: _open,
                    onSettings: () => _openSettings(),
                    onUpdates: () => _openSettings(SettingsScreen.updatesTopic),
                    onSleep: _sleepNow,
                  ),
                ),
              ),
              IgnorePointer(
                ignoring: !_controls,
                child: AnimatedOpacity(
                  opacity: _controls ? 1 : 0,
                  duration: const Duration(milliseconds: 350),
                  child: floor == null
                      ? _NoRooms(ha: ha, onClock: _toClock)
                      : _Controls(
                          house: house,
                          floor: floor,
                          filter: _filter,
                          ha: ha,
                          onFloor: (id) => setState(() {
                            _floorId = id;
                            if (_filter != null) {
                              // keep the filter if the new floor has that kind of thing
                              final f = house.where((x) => x.floor.id == id);
                              if (f.isEmpty || !f.first.kinds.contains(_filter)) _filter = null;
                            }
                          }),
                          onFilter: (k) => setState(() => _filter = k),
                          onClock: _toClock,
                        ),
                ),
              ),
              Positioned(top: 14, left: 0, right: 0, child: Center(child: _LinkNotice(ha: ha, onSettings: _openSettings))),
              if (_dimmed)
                Positioned.fill(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _touched,
                    child: const ColoredBox(color: Color(0x99000000)),
                  ),
                ),
            ]),
            ),
          );
        },
      );
}

FloorView startFloor(List<FloorView> fs, Prefs p) {
  for (final f in fs) {
    if (f.floor.id == p.startFloor) return f;
  }
  for (final f in fs) {
    if (f.floor.level == 0) return f;
  }
  return fs.first;
}

// ------------------------------------------------------------------ the clock face

/// The forecast steps to show: the next 4 days or the next 5 hours (none when it's off).
List<Fc> forecastNow(HaClient ha) {
  final now = DateTime.now();
  return switch (ha.prefs.forecast) {
    'off' => const <Fc>[],
    'hourly' => ha.hourly.where((f) => f.time.isAfter(now.subtract(const Duration(minutes: 30)))).take(5).toList(),
    _ => ha.daily.where((f) => !f.time.isBefore(DateTime(now.year, now.month, now.day))).take(4).toList(),
  };
}

String weatherWord(String s) =>
    const {
      'clear-night': 'Clear',
      'cloudy': 'Cloudy',
      'exceptional': 'Unusual weather',
      'fog': 'Fog',
      'hail': 'Hail',
      'lightning': 'Thunder',
      'lightning-rainy': 'Thunderstorm',
      'partlycloudy': 'Partly cloudy',
      'pouring': 'Heavy rain',
      'rainy': 'Rain',
      'snowy': 'Snow',
      'snowy-rainy': 'Sleet',
      'sunny': 'Sunny',
      'windy': 'Windy',
      'windy-variant': 'Windy',
    }[s] ??
    '';

IconData weatherIcon(String s) => switch (s) {
      'sunny' => Icons.wb_sunny_outlined,
      'clear-night' => Icons.nightlight_outlined,
      'partlycloudy' => Icons.wb_cloudy_outlined,
      'cloudy' => Icons.cloud_outlined,
      'rainy' || 'pouring' => Icons.water_drop_outlined,
      'snowy' || 'snowy-rainy' || 'hail' => Icons.ac_unit,
      'lightning' || 'lightning-rainy' => Icons.bolt,
      'fog' => Icons.blur_on,
      'windy' || 'windy-variant' => Icons.air,
      _ => Icons.thermostat,
    };

/// "-4° Cloudy" from Home Assistant's weather, or ''.
String weatherLine(HaClient ha) {
  final w = ha.weather;
  if (w == null || w.unavailable) return '';
  final t = w.attrs['temperature'];
  final word = weatherWord(w.state);
  return [if (t is num) '${t.round()}°', if (word.isNotEmpty) word].join(' ');
}

class _Clockface extends StatelessWidget {
  const _Clockface({
    required this.house,
    required this.ha,
    required this.season,
    required this.onFloor,
    required this.onSettings,
    required this.onUpdates,
    required this.onSleep,
  });
  final List<FloorView> house;
  final HaClient ha;
  final Season season;
  final void Function(String?) onFloor;
  final VoidCallback onSettings;
  final VoidCallback onUpdates;
  final VoidCallback onSleep;

  @override
  Widget build(BuildContext context) {
    final w = ha.weather;
    final prefs = ha.prefs;
    final hilo = prefs.hilo ? ha.hilo : null;
    final update = kUpdate.value;
    final fcHourly = prefs.forecast == 'hourly';
    final forecast = forecastNow(ha);
    final side = prefs.forecastSide;
    // the forecast down the left takes the update note's place, so that moves top right
    final railLeft = side == 'left' && forecast.isNotEmpty;
    final line = weatherLine(ha);
    final battery = prefs.showBattery ? kBattery.value : null;
    final lightsOn = house.fold<int>(0, (a, f) => a + f.lightsOn);
    final temps = [for (final f in house) if (f.temp != null) f.temp!];
    final inside = temps.isEmpty ? null : temps.reduce((a, b) => a + b) / temps.length;
    // at Christmas the lights hang along the top, so the greeting and the pill move down
    final drop = season == Season.christmas ? 58.0 : 0.0;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(36, 24, 36, 24),
        child: Stack(children: [
          // a tap on the scenery opens the controls
          Positioned.fill(child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => onFloor(null))),
          // the greeting and the weather on the left, the pill (inside, lights, the tablet's battery)
          // on the right; on a narrow (portrait) screen the left side shrinks rather than run into it
          Positioned(
            top: drop,
            left: 0,
            right: 0,
            child: Row(children: [
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: MinuteBuilder(
                      builder: (now) => Row(mainAxisSize: MainAxisSize.min, children: [
                        SeasonGreeting(season: season, fallback: greeting(now), style: ts(26, shadows: kShadow)),
                        if (line.isNotEmpty) ...[
                          Text('  ·  ', style: ts(26, color: kSoft, shadows: kShadow)),
                          Icon(weatherIcon(w!.state), color: Colors.white, size: 26, shadows: kShadow),
                          const SizedBox(width: 8),
                          Text(line, style: ts(26, shadows: kShadow)),
                        ],
                      ]),
                    ),
                  ),
                ),
              ),
              if (inside != null || lightsOn > 0 || battery != null) ...[
                const SizedBox(width: 16),
                Press(
                  onTap: () => onFloor(null),
                  child: Glass(
                    radius: 999,
                    blur: true,
                    padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      if (inside != null) ...[
                        Text('INSIDE', style: ts(13, weight: FontWeight.w600, color: kSoft)),
                        const SizedBox(width: 8),
                        Text('${deg(inside)}°', style: ts(20, weight: FontWeight.w700)),
                      ],
                      if (inside != null && lightsOn > 0) Text('   ·   ', style: ts(18, color: kSoft)),
                      if (lightsOn > 0) ...[
                        const Icon(Icons.lightbulb, color: kWarm, size: 20),
                        const SizedBox(width: 6),
                        Text('$lightsOn on', style: ts(20, weight: FontWeight.w700)),
                      ],
                      // the tablet's battery (Settings → Tablet turns it off)
                      if (battery != null) ...[
                        if (inside != null || lightsOn > 0) Text('   ·   ', style: ts(18, color: kSoft)),
                        BatteryGlyph(level: battery.$1, charging: battery.$2, height: 15),
                        const SizedBox(width: 7),
                        Text('${battery.$1}%', style: ts(20, weight: FontWeight.w700)),
                      ],
                    ]),
                  ),
                ),
              ],
            ]),
          ),
          if (forecast.isNotEmpty && side != 'under')
            Positioned(
              top: drop + 72,
              left: side == 'left' ? 0 : null,
              right: side == 'left' ? null : 0,
              child: ForecastRail(items: forecast, hourly: fcHourly, h24: prefs.clock24),
            ),
          if (hilo != null && house.isNotEmpty)
            Positioned(
              left: 0,
              right: 0,
              bottom: 160,
              child: Center(child: HiloBanner(challenge: hilo, h24: prefs.clock24)),
            ),
          if (update != null)
            Positioned(
              left: railLeft ? null : 0,
              right: railLeft ? 0 : null,
              top: railLeft ? drop + 72 : null,
              bottom: railLeft ? null : 150,
              child: Pill(label: 'Update ${update.version}', icon: Icons.system_update_alt, iconColor: kPlug, blur: true, onTap: onUpdates),
            ),
          Positioned(
            left: 0,
            bottom: 0,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              RoundButton(
                icon: Icons.settings,
                onTap: () => toast(context, 'Hold to open Settings'),
                onLongPress: onSettings,
              ),
              const SizedBox(height: 14),
              RoundButton(icon: Icons.nightlight_round, onTap: onSleep),
            ]),
          ),
          if (ha.locks.isNotEmpty)
            Positioned(
              right: 0,
              bottom: 0,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                for (final (i, l) in ha.locks.take(3).indexed) ...[
                  if (i > 0) const SizedBox(height: 12),
                  LockBadge(lock: l, ha: ha, named: ha.locks.length > 1),
                ],
              ]),
            ),
          if (house.isNotEmpty)
            Positioned(
              left: 96,
              right: 96,
              bottom: 0,
              child: Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Glass(
                    radius: 36,
                    blur: true,
                    strength: 1.15,
                    padding: const EdgeInsets.all(14),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      for (var i = 0; i < house.length; i++) ...[
                        if (i > 0) const SizedBox(width: 14),
                        _DockFloor(f: house[i], onTap: () => onFloor(house[i].floor.id)),
                      ],
                    ]),
                  ),
                ),
              ),
            ),
        ]),
      ),
    );
  }
}

/// The forecast down the right of the clock: the next days (high and low) or the next hours.
class ForecastRail extends StatelessWidget {
  const ForecastRail({super.key, required this.items, required this.hourly, required this.h24});
  final List<Fc> items;
  final bool hourly;
  final bool h24;

  @override
  Widget build(BuildContext context) {
    final today = DateTime.now();
    String label(Fc f) {
      if (hourly) return shortTime(f.time, h24);
      final same = f.time.year == today.year && f.time.month == today.month && f.time.day == today.day;
      return same ? 'Today' : shortDay(f.time);
    }

    return SizedBox(
      width: 92,
      child: Glass(
        radius: 26,
        blur: true,
        padding: const EdgeInsets.fromLTRB(6, 14, 6, 14),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) const SizedBox(height: 12),
            Text(label(items[i]), maxLines: 1, style: ts(13, weight: FontWeight.w600, color: kSoft)),
            const SizedBox(height: 5),
            Icon(weatherIcon(items[i].condition), color: Colors.white, size: 26),
            const SizedBox(height: 4),
            Text(items[i].temp == null ? '—' : '${items[i].temp!.round()}°', style: ts(18, weight: FontWeight.w700, height: 1.1)),
            if (!hourly && items[i].low != null)
              Text('${items[i].low!.round()}°', style: ts(14, color: kSoft, height: 1.2)),
            if (hourly && (items[i].rain ?? 0) >= 30)
              Text('${items[i].rain}%', style: ts(13, color: kCool, height: 1.2)),
          ],
        ]),
      ),
    );
  }
}

/// The forecast in one glass row, directly under the big clock. Drawn on the scene's
/// 1920 x 1080 canvas (so sizes here are canvas pixels, about 3/4 of that on the tablet).
class ForecastRow extends StatelessWidget {
  const ForecastRow({super.key, required this.items, required this.hourly, required this.h24});
  final List<Fc> items;
  final bool hourly;
  final bool h24;

  @override
  Widget build(BuildContext context) {
    final today = DateTime.now();
    String label(Fc f) {
      if (hourly) return shortTime(f.time, h24);
      final same = f.time.year == today.year && f.time.month == today.month && f.time.day == today.day;
      return same ? 'Today' : shortDay(f.time);
    }

    return Glass(
      radius: 44,
      blur: true,
      padding: const EdgeInsets.symmetric(horizontal: 34, vertical: 18),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        for (var i = 0; i < items.length; i++) ...[
          if (i > 0)
            Container(width: 1.5, height: 70, margin: const EdgeInsets.symmetric(horizontal: 30), color: const Color(0x33FFFFFF)),
          Column(mainAxisSize: MainAxisSize.min, children: [
            Text(label(items[i]), style: ts(24, weight: FontWeight.w600, color: kSoft)),
            const SizedBox(height: 6),
            Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.center, children: [
              Icon(weatherIcon(items[i].condition), color: Colors.white, size: 40),
              const SizedBox(width: 12),
              Text(items[i].temp == null ? '—' : '${items[i].temp!.round()}°', style: ts(34, weight: FontWeight.w700, height: 1.0)),
              if (!hourly && items[i].low != null) ...[
                const SizedBox(width: 8),
                Text('${items[i].low!.round()}°', style: ts(26, color: kSoft, height: 1.0)),
              ],
              if (hourly && (items[i].rain ?? 0) >= 30) ...[
                const SizedBox(width: 8),
                Text('${items[i].rain}%', style: ts(22, color: kCool, height: 1.0)),
              ],
            ]),
          ]),
        ],
      ]),
    );
  }
}

/// "Hilo challenge tomorrow, 4–8 PM · Pre-heating from 2 PM", above the dock, from the Hilo
/// integration. Changes as the challenge goes: pre-heating, the challenge itself, recovery.
class HiloBanner extends StatelessWidget {
  const HiloBanner({super.key, required this.challenge, required this.h24});
  final HiloChallenge challenge;
  final bool h24;

  @override
  Widget build(BuildContext context) {
    final h = challenge;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(h.start.year, h.start.month, h.start.day).difference(today).inDays;
    // only once it's close: within two days, or happening
    if (day > 1 && h.state == 'scheduled') return const SizedBox.shrink();
    final when = switch (day) {
      0 => 'today',
      1 => 'tomorrow',
      _ => 'on ${longDate(h.start).split(',').first}',
    };
    final range = timeRange(h.start, h.end, h24);
    final inChallenge = h.state == 'reduction' || (!now.isBefore(h.start) && now.isBefore(h.end));
    final inPreheat = !inChallenge &&
        (h.state == 'pre_heat' || (h.preheat != null && !now.isBefore(h.preheat!) && now.isBefore(h.start)));
    final inRecovery = !inChallenge && !inPreheat && (h.state == 'recovery' || !now.isBefore(h.end));
    final (String title, String sub, Color c) = inChallenge
        ? ('Hilo challenge now', 'Save energy until ${shortTime(h.end, h24)}', kHeat)
        : inPreheat
            ? ('Pre-heating for a Hilo challenge', 'Challenge $range: save energy then', kWarm)
            : inRecovery
                ? ('Hilo challenge over', h.recoveryEnd != null ? 'Back to normal at ${shortTime(h.recoveryEnd!, h24)}' : 'Back to normal soon', kPlug)
                : (
                    'Hilo challenge $when, $range',
                    h.preheat != null ? 'Pre-heating from ${shortTime(h.preheat!, h24)}' : 'Save energy during it',
                    kWarm,
                  );
    return Glass(
      radius: 30,
      blur: true,
      strength: 1.1,
      padding: const EdgeInsets.fromLTRB(12, 10, 24, 10),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(shape: BoxShape.circle, color: c.withAlpha(60), border: Border.all(color: c.withAlpha(190), width: 1.5)),
          child: Icon(Icons.bolt_rounded, color: c, size: 26),
        ),
        const SizedBox(width: 12),
        Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: ts(19, weight: FontWeight.w700, height: 1.15)),
          Text(sub, style: ts(15, color: kSoft, height: 1.2)),
        ]),
      ]),
    );
  }
}

/// The lock on the clock screen: green and shut when locked, red and open when unlocked,
/// with its battery underneath. Tap to lock or unlock (it asks first).
class LockBadge extends StatelessWidget {
  const LockBadge({super.key, required this.lock, required this.ha, this.named = false});
  final Ent lock;
  final HaClient ha;
  final bool named;

  @override
  Widget build(BuildContext context) {
    final (Color c, IconData icon, String word) = switch (lock.state) {
      'locked' => (kLocked, Icons.lock_rounded, 'Locked'),
      'unlocked' || 'open' => (kUnlocked, Icons.lock_open_rounded, 'Unlocked'),
      'locking' => (kWarm, Icons.lock_clock, 'Locking'),
      'unlocking' || 'opening' => (kWarm, Icons.lock_clock, 'Unlocking'),
      'jammed' => (kUnlocked, Icons.warning_amber_rounded, 'Jammed'),
      _ => (kFaint, Icons.lock_outline, 'Unavailable'),
    };
    final bat = ha.batteryOf(lock);
    final low = bat != null && bat < 20;
    final name = ha.prefs.names[lock.id] ?? lock.friendly;
    return Press(
      onTap: lock.unavailable
          ? null
          : () async {
              final locked = lock.locked;
              final ok = await confirmLock(context, ha.prefs, name, lock: !locked);
              if (ok) ha.setLock(lock, !locked);
            },
      onLongPress: () => showItemPanel(context, item: Item(lock, Kind.lock, name), ha: ha, room: ha.roomOf(lock.id)),
      child: SizedBox(
        width: 92,
        child: Glass(
          radius: 26,
          blur: true,
          padding: const EdgeInsets.fromLTRB(8, 12, 8, 11),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 250),
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: c.withAlpha(56),
                border: Border.all(color: c.withAlpha(200), width: 2),
              ),
              child: Icon(icon, color: c, size: 28, semanticLabel: '$name: $word'),
            ),
            const SizedBox(height: 7),
            if (bat != null)
              Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(low ? Icons.battery_alert : Icons.battery_std, size: 16, color: low ? kUnlocked : kSoft),
                const SizedBox(width: 2),
                Text('$bat%', style: ts(15, weight: FontWeight.w700, color: low ? kUnlocked : Colors.white)),
                if (ha.hasAutomations(lock.id)) const Icon(Icons.bolt, size: 15, color: kWarm),
              ])
            else
              Text(word, style: ts(13, color: kSoft)),
            if (named)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(12, color: kSoft)),
              ),
          ]),
        ),
      ),
    );
  }
}

class _DockFloor extends StatelessWidget {
  const _DockFloor({required this.f, required this.onTap});
  final FloorView f;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = f.temp;
    final on = f.lightsOn;
    return Press(
      onTap: onTap,
      child: SizedBox(
        width: 196,
        height: 116,
        child: Glass(
          radius: 24,
          strength: 1.2,
          padding: const EdgeInsets.fromLTRB(18, 14, 16, 14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(
                switch (f.floor.level) {
                  null || 0 => Icons.home_outlined,
                  > 0 => Icons.arrow_upward_rounded,
                  _ => Icons.arrow_downward_rounded,
                },
                color: kSoft,
                size: 22,
              ),
              const Spacer(),
              if (on > 0) ...[
                const Icon(Icons.lightbulb, color: kWarm, size: 18),
                const SizedBox(width: 4),
                Text('$on', style: ts(16, weight: FontWeight.w700)),
              ],
            ]),
            const Spacer(),
            Text(f.floor.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(21, weight: FontWeight.w700)),
            Text(
              [if (t != null) '${deg(t)}°', on > 0 ? '$on ${on == 1 ? 'light' : 'lights'} on' : 'Lights off'].join(' · '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: ts(15, color: kSoft),
            ),
          ]),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ the controls

IconData kindIcon(Kind k) => switch (k) {
      Kind.light => Icons.lightbulb_outline,
      Kind.climate => Icons.thermostat,
      Kind.plug => Icons.power_outlined,
      Kind.lock => Icons.lock_outline,
    };

class _Controls extends StatelessWidget {
  const _Controls({
    required this.house,
    required this.floor,
    required this.filter,
    required this.ha,
    required this.onFloor,
    required this.onFilter,
    required this.onClock,
  });
  final List<FloorView> house;
  final FloorView floor;
  final Kind? filter;
  final HaClient ha;
  final ValueChanged<String> onFloor;
  final ValueChanged<Kind?> onFilter;
  final VoidCallback onClock;

  @override
  Widget build(BuildContext context) {
    final line = weatherLine(ha);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(28, 18, 28, 18),
        child: Column(children: [
          Row(children: [
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(children: [
                  for (final f in house)
                    Padding(
                      padding: const EdgeInsets.only(right: 10),
                      child: Pill(label: f.floor.name, big: true, picked: f.floor.id == floor.floor.id, onTap: () => onFloor(f.floor.id)),
                    ),
                ]),
              ),
            ),
            const SizedBox(width: 16),
            MinuteBuilder(
              builder: (now) => Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Text(clockLabel(now.hour * 60 + now.minute, ha.prefs.clock24), style: ts(24, weight: FontWeight.w700, height: 1.1)),
                if (line.isNotEmpty) Text(line, style: ts(15, color: kSoft)),
              ]),
            ),
            const SizedBox(width: 16),
            RoundButton(icon: Icons.schedule_rounded, size: 56, onTap: onClock),
          ]),
          const SizedBox(height: 14),
          Row(children: [
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(children: [
                  Pill(label: 'All', icon: Icons.grid_view_rounded, picked: filter == null, onTap: () => onFilter(null)),
                  for (final k in Kind.values)
                    if (floor.kinds.contains(k))
                      Padding(
                        padding: const EdgeInsets.only(left: 10),
                        child: Pill(
                          label: k == Kind.light ? 'Lights · ${floor.lightsOn} on' : k.label,
                          icon: kindIcon(k),
                          iconColor: switch (k) {
                            Kind.light => kWarm,
                            Kind.climate => kHeat,
                            Kind.plug => kPlug,
                            Kind.lock => kCool,
                          },
                          picked: filter == k,
                          onTap: () => onFilter(filter == k ? null : k),
                        ),
                      ),
                ]),
              ),
            ),
            if (floor.lightsOn > 0) ...[
              const SizedBox(width: 12),
              Pill(label: 'Lights off', icon: Icons.lightbulb_outline, onTap: () => ha.lightsOff(floor.lights)),
            ],
          ]),
          const SizedBox(height: 18),
          Expanded(child: _RoomGrid(floor: floor, filter: filter, ha: ha)),
        ]),
      ),
    );
  }
}

/// The room cards, shared out so the floor fills the screen: one column per room when
/// there's room for it (big rooms get extra width), otherwise columns of cards.
class _RoomGrid extends StatelessWidget {
  const _RoomGrid({required this.floor, required this.filter, required this.ha});
  final FloorView floor;
  final Kind? filter;
  final HaClient ha;

  static const double _gap = 16, _minCol = 290, _cardChrome = 74;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final rooms = [
          for (final r in floor.rooms) (r, [for (final i in r.items) if (filter == null || i.kind == filter) i])
        ].where((x) => x.$2.isNotEmpty).toList();
        if (rooms.isEmpty) {
          return Align(
            alignment: Alignment.topLeft,
            child: Glass(
              strength: 0.9,
              padding: const EdgeInsets.all(24),
              child: Text('Nothing for that filter on ${floor.floor.name}.', style: ts(19, color: kSoft)),
            ),
          );
        }
        final cols = (c.maxWidth / _minCol).floor().clamp(1, 12).toInt();
        Widget card(Room r, List<Item> items) => _RoomCard(room: r, items: items, ha: ha);
        final unit = (c.maxWidth - _gap * (cols - 1)) / cols;
        double inner(int span) => unit * span + _gap * (span - 1) - 28; // a card's width inside its padding

        if (rooms.length <= cols) {
          // every room gets its own column; the extra columns go to the tallest rooms
          final span = List<int>.filled(rooms.length, 1);
          double height(int i) => tilesHeight(rooms[i].$2, perRowFor(inner(span[i])));
          for (var extra = cols - rooms.length; extra > 0; extra--) {
            var best = 0;
            for (var i = 1; i < rooms.length; i++) {
              final hi = height(i), hb = height(best);
              if (hi > hb + 1 || ((hi - hb).abs() <= 1 && span[i] < span[best])) best = i;
            }
            // a room that's already short enough doesn't need more width
            if (span[best] >= 3 || tilesHeight(rooms[best].$2, perRowFor(inner(span[best] + 1))) >= height(best) - 1) break;
            span[best]++;
          }
          return SingleChildScrollView(
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              for (var i = 0; i < rooms.length; i++) ...[
                if (i > 0) const SizedBox(width: _gap),
                Expanded(flex: span[i], child: card(rooms[i].$1, rooms[i].$2)),
              ],
            ]),
          );
        }

        // more rooms than columns: each room goes under the shortest column so far
        final heights = List<double>.filled(cols, 0);
        final lists = List.generate(cols, (_) => <Widget>[]);
        for (final (room, items) in rooms) {
          var best = 0;
          for (var i = 1; i < cols; i++) {
            if (heights[i] < heights[best]) best = i;
          }
          heights[best] += _cardChrome + tilesHeight(items, perRowFor(inner(1))) + _gap;
          lists[best].add(Padding(padding: const EdgeInsets.only(bottom: _gap), child: card(room, items)));
        }
        return SingleChildScrollView(
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (var i = 0; i < cols; i++) ...[
              if (i > 0) const SizedBox(width: _gap),
              Expanded(child: Column(children: lists[i])),
            ],
          ]),
        );
      });
}

IconData roomIcon(String name) {
  final n = name.toLowerCase();
  if (n.contains('kitchen')) return Icons.kitchen_outlined;
  if (n.contains('living') || n.contains('family')) return Icons.weekend_outlined;
  if (n.contains('dining')) return Icons.dining_outlined;
  if (n.contains('bath') || n.contains('toilet') || n.contains('washroom')) return Icons.bathtub_outlined;
  if (n.contains('office') || n.contains('study')) return Icons.computer_outlined;
  if (n.contains('server') || n.contains('junk') || n.contains('storage')) return Icons.dns_outlined;
  if (n.contains('laundry')) return Icons.local_laundry_service_outlined;
  if (n.contains('garage')) return Icons.garage_outlined;
  if (n.contains('tv') || n.contains('theatre') || n.contains('theater')) return Icons.tv;
  if (n.contains('water heater') || n.contains('utility') || n.contains('mechanical')) return Icons.water_drop_outlined;
  if (n.contains('basement')) return Icons.weekend_outlined;
  if (n.contains('bed') || n.contains('nursery') || n.endsWith(' room')) return Icons.bed_outlined;
  return Icons.meeting_room_outlined;
}

class _RoomCard extends StatelessWidget {
  const _RoomCard({required this.room, required this.items, required this.ha});
  final Room room;
  final List<Item> items;
  final HaClient ha;

  @override
  Widget build(BuildContext context) {
    final t = room.temp;
    final on = room.items.where((i) => i.kind == Kind.light && i.ent.on).length;
    return Glass(
      radius: 28,
      strength: 0.85,
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(
          height: 36,
          child: Row(children: [
            const SizedBox(width: 4),
            Icon(room.area.id == kNoRoomId ? Icons.help_outline_rounded : roomIcon(room.area.name), color: kSoft, size: 22),
            const SizedBox(width: 10),
            Expanded(
              child: Text(room.area.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(20, weight: FontWeight.w700)),
            ),
            if (on > 0) ...[
              const Icon(Icons.lightbulb, color: kWarm, size: 17),
              const SizedBox(width: 3),
              Text('$on', style: ts(16, weight: FontWeight.w600)),
              const SizedBox(width: 12),
            ],
            if (t != null) Text('${deg(t)}°', style: ts(18, weight: FontWeight.w600, color: kSoft)),
            const SizedBox(width: 4),
          ]),
        ),
        const SizedBox(height: 10),
        RoomTiles(items: items, ha: ha, room: roomName(room.area)),
      ]),
    );
  }
}

class _NoRooms extends StatelessWidget {
  const _NoRooms({required this.ha, required this.onClock});
  final HaClient ha;
  final VoidCallback onClock;

  @override
  Widget build(BuildContext context) {
    final loading = ha.link == Link.connecting || (ha.link == Link.live && ha.states.isEmpty);
    return SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: Glass(
            strength: 0.9,
            padding: const EdgeInsets.all(30),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(loading ? 'Loading your home…' : 'No rooms to show yet', style: ts(26, weight: FontWeight.w700)),
              const SizedBox(height: 10),
              Text(
                loading
                    ? 'Getting your floors and rooms from Home Assistant.'
                    : 'Foyer Home shows lights, thermostats, plugs and locks that have a room (area) in Home Assistant. '
                        'Give your devices rooms, and the rooms floors, under Settings → Areas, labels & zones.',
                textAlign: TextAlign.center,
                style: ts(17, color: kSoft, height: 1.4),
              ),
              const SizedBox(height: 20),
              Pill(label: 'Back to the clock', icon: Icons.schedule_rounded, onTap: onClock),
            ]),
          ),
        ),
      ),
    );
  }
}

class _LinkNotice extends StatelessWidget {
  const _LinkNotice({required this.ha, required this.onSettings});
  final HaClient ha;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    final (String text, IconData icon, VoidCallback? tap) = switch (ha.link) {
      Link.live || Link.off => ('', Icons.check, null),
      Link.connecting => ('Connecting to Home Assistant…', Icons.sync, null),
      Link.failed => ("Can't reach Home Assistant · Tap to try now", Icons.cloud_off_outlined, ha.retryNow),
      Link.badToken => ('Home Assistant turned down the token · Open Settings', Icons.lock_outline, onSettings),
    };
    if (text.isEmpty) return const SizedBox.shrink();
    return Pill(label: text, icon: icon, blur: true, onTap: tap);
  }
}

// ------------------------------------------------------------------ little helpers

/// Rebuilds on the minute.
class MinuteBuilder extends StatefulWidget {
  const MinuteBuilder({super.key, required this.builder});
  final Widget Function(DateTime now) builder;
  @override
  State<MinuteBuilder> createState() => _MinuteBuilderState();
}

class _MinuteBuilderState extends State<MinuteBuilder> {
  Timer? _t;
  DateTime _now = DateTime.now();

  @override
  void initState() {
    super.initState();
    _schedule();
  }

  void _schedule() {
    _t = Timer(Duration(seconds: 61 - DateTime.now().second), () {
      if (!mounted) return;
      setState(() => _now = DateTime.now());
      _schedule();
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(_now);
}

/// A short glass note near the bottom of the screen.
void toast(BuildContext context, String text) {
  final overlay = Overlay.maybeOf(context);
  if (overlay == null) return;
  late OverlayEntry entry;
  entry = OverlayEntry(
    builder: (_) => Positioned(
      left: 0,
      right: 0,
      bottom: 150,
      child: IgnorePointer(child: Center(child: Pill(label: text, blur: true))),
    ),
  );
  overlay.insert(entry);
  Timer(const Duration(milliseconds: 2200), entry.remove);
}

/// The tablet's battery, drawn like the iPhone's: a little outlined battery filled to its level,
/// green while charging (with a bolt), red at 20% and under.
class BatteryGlyph extends StatelessWidget {
  const BatteryGlyph({super.key, required this.level, required this.charging, this.height = 19});
  final int level;
  final bool charging;
  final double height;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: height * 2,
        height: height,
        child: CustomPaint(painter: _BatteryPainter(level.clamp(0, 100) / 100, charging)),
      );
}

class _BatteryPainter extends CustomPainter {
  _BatteryPainter(this.level, this.charging);
  final double level;
  final bool charging;

  @override
  void paint(Canvas canvas, Size size) {
    final u = size.height / 19; // drawn at 19 tall, scaled
    canvas.save();
    canvas.scale(u);
    final sz = size / u;
    final body = RRect.fromRectAndRadius(Rect.fromLTWH(1, 1, sz.width - 6, sz.height - 2), const Radius.circular(5));
    final tip = RRect.fromRectAndRadius(Rect.fromLTWH(sz.width - 4, sz.height / 2 - 3.5, 3, 7), const Radius.circular(1.5));
    // a soft shadow, as the text beside it has
    final shadow = Paint()
      ..color = const Color(0x59000000)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4);
    canvas.drawRRect(body.shift(const Offset(0, 1)), shadow);
    canvas.drawRRect(body, Paint()..color = const Color(0x26FFFFFF));
    canvas.drawRRect(
        body,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..color = const Color(0xCCFFFFFF));
    canvas.drawRRect(tip, Paint()..color = const Color(0xCCFFFFFF));
    final color = charging ? kLocked : (level <= 0.2 ? kUnlocked : Colors.white);
    final inner = body.deflate(3);
    final w = max(inner.width * level, level > 0 ? 3.0 : 0.0);
    if (w > 0) {
      canvas.save();
      canvas.clipRRect(inner);
      canvas.drawRect(Rect.fromLTWH(inner.left, inner.top, w, inner.height), Paint()..color = color);
      canvas.restore();
    }
    if (charging) {
      // a bolt across the middle, cut out of the fill
      final c = body.center;
      final bolt = Path()
        ..moveTo(c.dx + 1.5, c.dy - 7)
        ..lineTo(c.dx - 4, c.dy + 1)
        ..lineTo(c.dx - 0.5, c.dy + 1)
        ..lineTo(c.dx - 1.5, c.dy + 7)
        ..lineTo(c.dx + 4, c.dy - 1)
        ..lineTo(c.dx + 0.5, c.dy - 1)
        ..close();
      canvas.drawPath(bolt, Paint()..color = Colors.white);
      canvas.drawPath(
          bolt,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1
            ..color = const Color(0x66000000));
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BatteryPainter old) => old.level != level || old.charging != charging;
}
