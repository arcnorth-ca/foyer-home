// Settings, laid out like Foyer TV's: topics down the left (the picked one is a white pill),
// their rows on the right. Opened by holding the gear on the clock screen.
import 'package:flutter/material.dart';
import 'glass.dart';
import 'ha.dart';
import 'home.dart' show startFloor;
import 'pin.dart';
import 'report.dart';
import 'scenes.dart';
import 'seasons.dart';
import 'stops.dart';
import 'store.dart';
import 'tiles.dart';
import 'update.dart';
import 'weatherfx.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.prefs, required this.ha, this.topic = 0});
  final Prefs prefs;
  final HaClient ha;
  final int topic;

  static const pinTopic = 4;
  static const updatesTopic = 6;
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late int _topic = widget.topic;
  String _version = '';
  // Updates
  bool _checking = false, _installing = false;
  double _progress = 0;
  String _updateMsg = '';
  String _scanMsg = '';

  static const _topics = [
    ('Home Assistant', Icons.home_work_outlined),
    ('Panel', Icons.dashboard_outlined),
    ('Screen', Icons.brightness_6_outlined),
    ('Tablet', Icons.tablet_android_outlined),
    ('PIN', Icons.dialpad_rounded),
    ('Hidden items', Icons.visibility_off_outlined),
    ('Updates', Icons.system_update_alt),
    ('About', Icons.info_outline),
  ];

  Prefs get p => widget.prefs;
  HaClient get ha => widget.ha;

  @override
  void initState() {
    super.initState();
    appVersion().then((v) {
      if (mounted) setState(() => _version = v);
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        body: NightBackdrop(
          child: SafeArea(
            child: AnimatedBuilder(
              animation: Listenable.merge([p, ha, kSeasonPreview, kUpdate, kVersion, kWeatherPreview]),
              builder: (context, _) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(
                  width: 360,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(36, 30, 20, 24),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        RoundButton(icon: Icons.arrow_back_rounded, size: 52, onTap: () => Navigator.pop(context)),
                        const SizedBox(width: 16),
                        Text('Settings', style: ts(40, weight: FontWeight.w700)),
                      ]),
                      const SizedBox(height: 26),
                      Expanded(
                        child: ListView(children: [
                          for (var i = 0; i < _topics.length; i++)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: _TopicRow(
                                label: _topics[i].$1,
                                icon: _topics[i].$2,
                                picked: i == _topic,
                                onTap: () => setState(() => _topic = i),
                              ),
                            ),
                        ]),
                      ),
                    ]),
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 38, 36, 0),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(_topics[_topic].$1, style: ts(32, weight: FontWeight.w700)),
                      const SizedBox(height: 20),
                      Expanded(child: ListView(padding: const EdgeInsets.only(bottom: 30), children: _rows(context))),
                    ]),
                  ),
                ),
              ]),
            ),
          ),
        ),
      );

  List<Widget> _rows(BuildContext context) => switch (_topic) {
        0 => _homeAssistant(context),
        1 => _panel(context),
        2 => _screen(context),
        3 => _tablet(context),
        4 => _pin(context),
        5 => _hidden(context),
        6 => _updates(context),
        _ => _about(context),
      };

  // ---------------------------------------------------------------- Home Assistant

  List<Widget> _homeAssistant(BuildContext context) {
    final status = switch (ha.link) {
      Link.live => 'Connected',
      Link.connecting => 'Connecting…',
      Link.off => 'Not connected',
      _ => ha.error.isEmpty ? 'Not connected' : ha.error,
    };
    final tok = p.token.trim();
    return [
      SettingRow(
        icon: Icons.link,
        title: 'Address',
        subtitle: 'Where Home Assistant is on your network',
        value: p.url,
        onTap: () async {
          final v = await askText(context, 'Home Assistant address', p.url, hint: 'http://192.168.2.20:8123');
          if (v == null || v.trim().isEmpty) return;
          await p.save((x) => x.url = normBase(v));
          await ha.restart();
        },
      ),
      SettingRow(
        icon: Icons.vpn_key_outlined,
        title: 'Access token',
        subtitle: 'Your profile in Home Assistant → Security → Long-lived access tokens',
        value: tok.length > 8 ? '•••• ${tok.substring(tok.length - 6)}' : (tok.isEmpty ? 'None' : '••••'),
        onTap: () async {
          final v = await askText(context, 'Paste the access token', '', hint: 'eyJhbGciOi…');
          if (v == null || v.trim().isEmpty) return;
          await p.save((x) => x.token = v.trim());
          await ha.restart();
        },
      ),
      SettingRow(
        icon: Icons.qr_code_scanner,
        title: 'Scan a new token',
        subtitle: _scanMsg.isEmpty ? 'From the QR code Home Assistant shows when you create one' : _scanMsg,
        value: 'Scan',
        onTap: () async {
          final r = await scanTokenQr(context);
          final tok = r.text == null ? null : readQr(r.text!).token;
          if (!mounted) return;
          setState(() => _scanMsg = r.error ??
              (r.text == null ? '' : (tok == null ? "That QR code doesn't have a Home Assistant token in it." : 'Token saved. Connecting…')));
          if (tok == null) return;
          await p.save((x) => x.token = tok);
          await ha.restart();
        },
      ),
      SettingRow(
        icon: ha.link == Link.live ? Icons.check_circle_outline : Icons.cloud_off_outlined,
        title: 'Connection',
        subtitle: status,
        value: 'Reconnect',
        onTap: () => ha.restart(),
      ),
    ];
  }

  // ---------------------------------------------------------------- Panel

  List<Widget> _panel(BuildContext context) {
    final house = ha.house();
    final start = house.isEmpty ? null : startFloor(house, p);
    final idle = _idleChoices.firstWhere((c) => c.$1 == p.idleSecs, orElse: () => (p.idleSecs, '${p.idleSecs} seconds')).$2;
    return [
      SettingRow(
        icon: Icons.layers_outlined,
        title: 'Start on',
        subtitle: 'The floor the controls open on',
        value: start?.floor.name ?? '—',
        onTap: house.isEmpty
            ? null
            : () async {
                final v = await choose<String>(context, 'Start on', [
                  for (final f in house) (f.floor.id, f.floor.name),
                ], start?.floor.id);
                if (v != null) await p.save((x) => x.startFloor = v);
              },
      ),
      SettingRow(
        icon: Icons.schedule_rounded,
        title: 'Back to the clock',
        subtitle: 'After the controls go untouched for',
        value: idle,
        onTap: () async {
          final v = await choose<int>(context, 'Back to the clock after', _idleChoices, p.idleSecs);
          if (v != null) await p.save((x) => x.idleSecs = v);
        },
      ),
      SettingRow(
        icon: Icons.access_time,
        title: 'Clock',
        subtitle: '12-hour or 24-hour time',
        value: p.clock24 ? '24-hour' : '12-hour',
        onTap: () => p.save((x) => x.clock24 = !x.clock24),
      ),
      SettingRow(
        icon: Icons.landscape_outlined,
        title: 'Scenery',
        subtitle: 'Behind the clock and the controls',
        value: p.scene.isEmpty ? 'Changes through the day' : (kPhotoScenes[p.scene]?.name ?? p.scene),
        onTap: () async {
          final v = await choose<String>(context, 'Scenery', [
            ('', 'Changes through the day'),
            for (final k in kSceneOrder) (k, kPhotoScenes[k]!.name),
          ], p.scene);
          if (v != null) await p.save((x) => x.scene = v);
        },
      ),
      SettingRow(
        icon: Icons.wb_cloudy_outlined,
        title: 'Forecast on the clock',
        subtitle: "From Home Assistant's weather, on the clock",
        value: switch (p.forecast) { 'hourly' => 'Next hours', 'off' => 'Off', _ => 'Next days' },
        onTap: () async {
          final v = await choose<String>(context, 'Forecast on the clock', const [
            ('daily', 'Next days'),
            ('hourly', 'Next hours'),
            ('off', 'Off'),
          ], p.forecast);
          if (v != null) await p.save((x) => x.forecast = v);
        },
      ),
      if (p.forecast != 'off')
        SettingRow(
          icon: Icons.view_quilt_outlined,
          title: 'Where the forecast goes',
          value: switch (p.forecastSide) { 'left' => 'Left side', 'under' => 'Under the time', _ => 'Right side' },
          onTap: () async {
            final v = await choose<String>(context, 'Where the forecast goes', const [
              ('left', 'Left side'),
              ('under', 'Under the time'),
              ('right', 'Right side'),
            ], p.forecastSide);
            if (v != null) await p.save((x) => x.forecastSide = v);
          },
        ),
      SettingRow(
        icon: Icons.bolt_rounded,
        title: 'Hilo challenges',
        subtitle: ha.hilo != null || ha.states.values.any((e) => e.attrs['next_events'] is List)
            ? 'Shows Hydro-Québec challenges above the floors, from the Hilo integration'
            : 'Shows Hydro-Québec challenges above the floors once the Hilo integration is in Home Assistant',
        trailing: Switch(value: p.hilo, onChanged: (v) => p.save((x) => x.hilo = v)),
        onTap: () => p.save((x) => x.hilo = !x.hilo),
      ),
      ..._weather(context),
      ..._holidays(context),
    ];
  }

  List<Widget> _weather(BuildContext context) {
    final preview = kWeatherPreview.value;
    final now = fxFor(ha.weather?.state);
    return [
      SettingRow(
        icon: Icons.thunderstorm_outlined,
        title: 'Weather on the background',
        subtitle: ha.weather == null
            ? 'Rain, snow or fog over the scenery when it is outside, once Home Assistant has a weather integration'
            : (now == FxKind.none
                ? "Rain, snow, thunderstorms or fog over the scenery when it's like that outside"
                : "It's ${kFxNames[now]!.toLowerCase()} outside, so that's on the clock now"),
        trailing: Switch(value: p.weatherFx, onChanged: (v) => p.save((x) => x.weatherFx = v)),
        onTap: () => p.save((x) => x.weatherFx = !x.weatherFx),
      ),
      SettingRow(
        icon: Icons.water_drop_outlined,
        title: 'Try the weather',
        subtitle: 'Shows it on the clock until you pick Off (not kept after a restart)',
        value: preview == null ? 'Off' : kFxNames[preview],
        onTap: () async {
          final v = await choose<String>(context, 'Try the weather', [
            ('off', 'Off'),
            for (final e in kFxNames.entries) (e.key.name, e.value),
          ], preview?.name ?? 'off');
          if (v == null) return;
          kWeatherPreview.value = v == 'off' ? null : FxKind.values.byName(v);
        },
      ),
    ];
  }

  List<Widget> _holidays(BuildContext context) {
    final preview = kSeasonPreview.value;
    final year = DateTime.now().year;
    final now = seasonFor(DateTime.now());
    return [
      SettingRow(
        icon: Icons.celebration_outlined,
        title: 'Holidays',
        subtitle: now != Season.none && p.seasonal
            ? "It's ${kSeasonLooks[now]!.name} week: ${seasonDates(now, year)}"
            : "Snow and lights at Christmas, hearts on Valentine's Day and more, the week around each day",
        trailing: Switch(value: p.seasonal, onChanged: (v) => p.save((x) => x.seasonal = v)),
        onTap: () => p.save((x) => x.seasonal = !x.seasonal),
      ),
      SettingRow(
        icon: Icons.auto_awesome_outlined,
        title: 'Try a holiday now',
        subtitle: 'Shows it on the clock until you pick Off (not kept after a restart)',
        value: preview == null ? 'Off' : kSeasonLooks[preview]!.name,
        onTap: () async {
          final v = await choose<String>(context, 'Try a holiday now', [
            ('off', 'Off'),
            for (final s in Season.values)
              if (s != Season.none) (s.name, '${kSeasonLooks[s]!.name} · ${seasonDates(s, year)}'),
          ], preview?.name ?? 'off');
          if (v == null) return;
          kSeasonPreview.value = v == 'off' ? null : Season.values.byName(v);
        },
      ),
    ];
  }

  static const List<(int, String)> _idleChoices = [
    (30, '30 seconds'),
    (60, '1 minute'),
    (90, '1½ minutes'),
    (120, '2 minutes'),
    (300, '5 minutes'),
    (0, 'Never'),
  ];

  // ---------------------------------------------------------------- Screen

  List<Widget> _screen(BuildContext context) => [
        SettingRow(
          icon: Icons.nightlight_outlined,
          title: 'Dim at night',
          subtitle: 'The clock dims itself; a touch brings it back',
          trailing: Switch(value: p.nightDim, onChanged: (v) => p.save((x) => x.nightDim = v)),
          onTap: () => p.save((x) => x.nightDim = !x.nightDim),
        ),
        if (p.nightDim) ...[
          SettingRow(
            icon: Icons.bedtime_outlined,
            title: 'From',
            value: clockLabel(p.dimFrom, p.clock24),
            onTap: () async {
              final v = await choose<int>(context, 'Dim from', [
                for (var m = 19 * 60; m <= 25 * 60; m += 30) (m % 1440, clockLabel(m % 1440, p.clock24)),
              ], p.dimFrom);
              if (v != null) await p.save((x) => x.dimFrom = v);
            },
          ),
          SettingRow(
            icon: Icons.wb_sunny_outlined,
            title: 'Until',
            value: clockLabel(p.dimTo, p.clock24),
            onTap: () async {
              final v = await choose<int>(context, 'Dim until', [
                for (var m = 5 * 60; m <= 10 * 60; m += 30) (m, clockLabel(m, p.clock24)),
              ], p.dimTo);
              if (v != null) await p.save((x) => x.dimTo = v);
            },
          ),
          SettingRow(
            icon: Icons.brightness_low,
            title: 'How dim',
            value: '${p.dimLevel}%',
            onTap: () async {
              final v = await choose<int>(context, 'Brightness when dimmed', [
                for (final n in const [1, 3, 6, 10, 15, 25]) (n, '$n%'),
              ], p.dimLevel);
              if (v != null) await p.save((x) => x.dimLevel = v);
            },
          ),
        ],
        SettingRow(
          icon: Icons.screen_rotation_outlined,
          title: 'Orientation',
          value: switch (p.orientation) { 'portrait' => 'Portrait', 'auto' => 'Turns with the tablet', _ => 'Landscape' },
          onTap: () async {
            final v = await choose<String>(context, 'Orientation', const [
              ('landscape', 'Landscape'),
              ('portrait', 'Portrait'),
              ('auto', 'Turns with the tablet'),
            ], p.orientation);
            if (v != null) await p.save((x) => x.orientation = v);
          },
        ),
      ];

  // ---------------------------------------------------------------- Tablet

  List<Widget> _tablet(BuildContext context) => [
        SettingRow(
          icon: Icons.battery_std_outlined,
          title: 'Battery on the clock',
          subtitle: "The tablet's battery, top right beside the inside temperature",
          trailing: Switch(value: p.showBattery, onChanged: (v) => p.save((x) => x.showBattery = v)),
          onTap: () => p.save((x) => x.showBattery = !x.showBattery),
        ),
        SettingRow(
          icon: Icons.battery_charging_full_outlined,
          title: 'Battery in Home Assistant',
          subtitle: 'Sends sensor.foyer_home_battery, for a smart plug that keeps the battery between 20% and 80%',
          trailing: Switch(value: p.reportBattery, onChanged: (v) => p.save((x) => x.reportBattery = v)),
          onTap: () => p.save((x) => x.reportBattery = !x.reportBattery),
        ),
        ValueListenableBuilder<bool?>(
          valueListenable: kIsHome,
          builder: (context, home, _) => SettingRow(
            icon: Icons.home_outlined,
            title: home == true ? 'Foyer Home is the home screen' : 'Make Foyer Home the home screen',
            subtitle: home == true
                ? 'Android opens it again by itself after a restart, an update or if it ever stops'
                : 'So it comes back by itself after a restart, an update or if it ever stops, and when someone presses Home. '
                    'Pick Foyer Home in the list.',
            value: home == true ? 'Change' : 'Open',
            onTap: () => kChannel.invokeMethod('homeSettings').catchError((Object _) => null),
          ),
        ),
      ];

  // ---------------------------------------------------------------- Hidden items

  List<Widget> _hidden(BuildContext context) {
    final all = ha.everything();
    if (all.isEmpty) {
      return [const SettingRow(icon: Icons.hourglass_empty, title: 'Nothing yet', subtitle: 'Connect to Home Assistant first')];
    }
    return [
      Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Text('Switch off anything you don\'t want on the panel. Foyer Home already leaves out light-strip segments, '
            'music modes and the water heater; switch those on to show them.', style: ts(16, color: kSoft, height: 1.4)),
      ),
      for (final (e, room) in all)
        SettingRow(
          icon: switch (kindOf(e.id)) {
            Kind.light => Icons.lightbulb_outline,
            Kind.climate => Icons.thermostat,
            Kind.lock => Icons.lock_outline,
            _ => Icons.power_outlined,
          },
          title: p.names[e.id] ?? e.friendly,
          subtitle: '$room · ${e.id}${ha.isAutoHidden(e.id) ? ' · left out by Foyer Home' : ''}',
          trailing: Switch(
            value: _visible(e.id),
            onChanged: (v) => _setVisible(e.id, v),
          ),
          onTap: () => _setVisible(e.id, !_visible(e.id)),
        ),
    ];
  }

  bool _visible(String id) => !p.hidden.contains(id) && (!ha.isAutoHidden(id) || p.shown.contains(id));

  Future<void> _setVisible(String id, bool v) => p.save((x) {
        if (v) {
          x.hidden.remove(id);
          if (ha.isAutoHidden(id)) x.shown.add(id);
        } else {
          x.hidden.add(id);
          x.shown.remove(id);
        }
      });

  // ---------------------------------------------------------------- Updates

  Future<void> _checkNow() async {
    setState(() {
      _checking = true;
      _updateMsg = '';
    });
    try {
      final u = await checkForUpdate(kVersion.value, p.githubToken);
      kUpdate.value = u;
      _updateMsg = u == null ? "You're up to date." : '';
    } catch (e) {
      _updateMsg = updateError(e);
    }
    if (mounted) setState(() => _checking = false);
  }

  Future<void> _install(UpdateInfo u) async {
    setState(() {
      _installing = true;
      _progress = 0;
      _updateMsg = '';
    });
    try {
      final r = await downloadAndInstall(u, p.githubToken, (x) {
        if (mounted) setState(() => _progress = x);
      });
      _updateMsg = switch (r) {
        'started' => 'Installing. When Android asks to update Foyer Home, tap Update; it opens again by itself.',
        'needsPermission' =>
          'Android needs your OK first: switch on "Allow from this source" for Foyer Home on the screen that opened, come back, and tap Install again.',
        _ => "Android couldn't start the install. Try again in a moment.",
      };
    } catch (e) {
      _updateMsg = updateError(e);
    }
    if (mounted) setState(() => _installing = false);
  }

  List<Widget> _updates(BuildContext context) {
    final u = kUpdate.value;
    final tok = cleanToken(p.githubToken);
    return [
      if (u != null) ...[
        SettingRow(
          icon: Icons.system_update_alt,
          title: 'Update available: Foyer Home ${u.version}',
          subtitle: _installing
              ? 'Downloading… ${(_progress * 100).round()}%'
              : 'Downloads from GitHub, then Android asks to update',
          value: _installing ? null : 'Install',
          onTap: _installing ? null : () => _install(u),
        ),
        if (u.notes.trim().isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 2, 6, 16),
            child: Text(plainNotes(u.notes), style: ts(16, color: kSoft, height: 1.45)),
          ),
      ],
      if (_updateMsg.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 0, 6, 14),
          child: Text(_updateMsg, style: ts(17, color: Colors.white, height: 1.4)),
        ),
      SettingRow(
        icon: Icons.info_outline,
        title: 'This version',
        value: kVersion.value.isEmpty ? (_version.isEmpty ? '—' : _version) : kVersion.value,
      ),
      SettingRow(
        icon: Icons.refresh,
        title: 'Check for updates',
        subtitle: 'From the releases at github.com/$kUpdateRepo',
        value: _checking ? 'Checking…' : 'Check now',
        onTap: _checking ? null : _checkNow,
      ),
      SettingRow(
        icon: Icons.update,
        title: 'Check by itself',
        subtitle: 'Every 6 hours; a note shows on the clock when there is one',
        trailing: Switch(value: p.autoUpdateCheck, onChanged: (v) => p.save((x) => x.autoUpdateCheck = v)),
        onTap: () => p.save((x) => x.autoUpdateCheck = !x.autoUpdateCheck),
      ),
      SettingRow(
        icon: Icons.vpn_key_outlined,
        title: 'GitHub access token',
        subtitle: 'Only while the repo is private: a fine-grained token with read access to its contents',
        value: tok.isEmpty ? 'None' : '•••• ${tok.length > 6 ? tok.substring(tok.length - 6) : ''}',
        onTap: () async {
          final v = await askText(context, 'GitHub access token', '', hint: 'github_pat_…');
          if (v == null) return;
          await p.save((x) => x.githubToken = cleanToken(v));
        },
      ),
    ];
  }

  // ---------------------------------------------------------------- About

  // ---------------------------------------------------------------- PIN

  /// Changes a PIN setting, after the current PIN.
  Future<void> _pinChange(BuildContext context, void Function(Prefs) change) async {
    if (!await checkPin(context, p, PinFor.manage)) return;
    await p.save(change);
  }

  List<Widget> _pin(BuildContext context) {
    final on = p.pin.isNotEmpty;
    Widget ask(IconData icon, String title, String sub, bool value, void Function(Prefs, bool) set) => SettingRow(
          icon: icon,
          title: title,
          subtitle: sub,
          trailing: Switch(value: value, onChanged: (v) => _pinChange(context, (x) => set(x, v))),
        );
    return [
      SettingRow(
        icon: Icons.dialpad_rounded,
        title: on ? 'PIN is on' : 'PIN',
        subtitle: on
            ? 'Tap to change it or turn it off'
            : "A 4-digit PIN so someone walking past can't unlock the door or change things",
        value: on ? 'On' : 'Off',
        onTap: () async {
          if (!on) {
            final v = await askNewPin(context);
            if (v == null) return;
            forgetPin();
            await p.save((x) {
              x.pin = v;
              x.pinUnlock = x.pinSettings = x.pinAutomations = true;
            });
            return;
          }
          if (!await checkPin(context, p, PinFor.manage) || !context.mounted) return;
          final what = await choose<String>(context, 'The PIN', const [('change', 'Change the PIN'), ('off', 'Turn the PIN off')], null);
          if (what == 'off') {
            await p.save((x) => x.pin = '');
          } else if (what == 'change' && context.mounted) {
            final v = await askNewPin(context);
            if (v == null) return;
            forgetPin();
            await p.save((x) => x.pin = v);
          }
        },
      ),
      if (on) ...[
        ask(Icons.lock_open_rounded, 'Ask for it to unlock doors', 'Locking never asks', p.pinUnlock, (x, v) => x.pinUnlock = v),
        ask(Icons.settings_outlined, 'Ask for it to open Settings', 'Holding the gear, or tapping an update', p.pinSettings,
            (x, v) => x.pinSettings = v),
        ask(Icons.bolt, 'Ask for it to change automations', 'Saving, deleting, switching on and off, running', p.pinAutomations,
            (x, v) => x.pinAutomations = v),
      ],
      const SettingRow(
        icon: Icons.help_outline,
        title: 'Forgot the PIN?',
        subtitle: "Clear Foyer Home's storage in the tablet's Android settings (Apps → Foyer Home → Storage), "
            'then set it up again. After the right PIN, Settings and automations stay open for a minute.',
      ),
    ];
  }

  // ---------------------------------------------------------------- About

  /// How long Foyer Home has been running, and when it last stopped unexpectedly (and why).
  Widget _runningRow(BuildContext context) {
    final last = kStops.isEmpty ? null : kStops.first;
    final notHome = kIsHome.value == false ? " It isn't the home screen, so Android won't reopen it by itself (Settings → Tablet)." : '';
    return SettingRow(
      icon: last == null ? Icons.check_circle_outline : Icons.history,
      title: 'Running since ${whenText(kStarted, h24: p.clock24)}',
      subtitle: last == null
          ? 'No unexpected stops in the last 2 weeks.$notHome'
          : 'Before that, it ${last.kind} ${whenText(last.time, h24: p.clock24)}'
              '${kStops.length > 1 ? ' (${kStops.length} times in 2 weeks)' : ''}. Report a problem has the details.$notHome',
      onTap: last == null ? null : () => showReport(context, ha),
    );
  }

  List<Widget> _about(BuildContext context) => [
        SettingRow(icon: Icons.cottage_outlined, title: 'Foyer Home', subtitle: 'A calm wall panel for Home Assistant', value: _version),
        const SettingRow(
          icon: Icons.photo_outlined,
          title: 'Scenery',
          subtitle: "From Foyer TV. Photos by Christian Joudrey, John Fowler and Jonny Gios on Unsplash",
        ),
        _runningRow(context),
        SettingRow(
          icon: Icons.bug_report_outlined,
          title: 'Report a problem',
          subtitle: "Puts what's going on (versions, connection, recent errors) into a message you can send. "
              'Never your tokens or PIN.',
          onTap: () => showReport(context, ha),
        ),
        SettingRow(
          icon: Icons.restart_alt,
          title: 'Start over',
          subtitle: 'Forget the Home Assistant address and token and show the first-run setup',
          onTap: () async {
            final ok = await confirm(context, 'Start over?', 'Start over');
            if (!ok) return;
            await ha.stop();
            await p.save((x) {
              x.url = '';
              x.token = '';
            });
            if (context.mounted) Navigator.of(context).popUntil((r) => r.isFirst);
          },
        ),
      ];
}

class _TopicRow extends StatelessWidget {
  const _TopicRow({required this.label, required this.icon, required this.picked, required this.onTap});
  final String label;
  final IconData icon;
  final bool picked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Press(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: picked ? Colors.white : Colors.transparent,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Row(children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: picked ? const Color(0x14000000) : const Color(0x1FFFFFFF),
                borderRadius: BorderRadius.circular(13),
              ),
              child: Icon(icon, color: picked ? kInk : Colors.white, size: 24),
            ),
            const SizedBox(width: 16),
            Expanded(child: Text(label, style: ts(21, weight: FontWeight.w600, color: picked ? kInk : Colors.white))),
          ]),
        ),
      );
}

/// A row on the right of Settings (Foyer's dark rounded rows).
class SettingRow extends StatelessWidget {
  const SettingRow({super.key, required this.icon, required this.title, this.subtitle, this.value, this.trailing, this.onTap});
  final IconData icon;
  final String title;
  final String? subtitle;
  final String? value;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Press(
          scale: 0.985,
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 18),
            decoration: BoxDecoration(
              color: const Color(0x14FFFFFF),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: const Color(0x14FFFFFF)),
            ),
            child: Row(children: [
              Icon(icon, color: kSoft, size: 26),
              const SizedBox(width: 18),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: ts(20, weight: FontWeight.w600)),
                  if (subtitle != null && subtitle!.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(subtitle!, style: ts(15, color: kSoft, height: 1.3)),
                  ],
                ]),
              ),
              if (value != null && value!.isNotEmpty) ...[
                const SizedBox(width: 14),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 300),
                  child: Text(value!, textAlign: TextAlign.right, maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(17, color: kSoft)),
                ),
              ],
              if (trailing != null) ...[const SizedBox(width: 12), trailing!],
              if (trailing == null && onTap != null) ...[
                const SizedBox(width: 8),
                const Icon(Icons.chevron_right_rounded, color: kFaint, size: 26),
              ],
            ]),
          ),
        ),
      );
}

/// Pick one of a few choices in a glass card.
Future<T?> choose<T>(BuildContext context, String title, List<(T, String)> options, T? current) => glassDialog<T>(
      context,
      (ctx) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: ts(26, weight: FontWeight.w700)),
        const SizedBox(height: 18),
        Flexible(
          child: SingleChildScrollView(
            child: Wrap(spacing: 10, runSpacing: 10, children: [
              for (final (v, label) in options) Pill(label: label, picked: v == current, onTap: () => Navigator.pop(ctx, v)),
            ]),
          ),
        ),
      ]),
      width: 640,
    );
