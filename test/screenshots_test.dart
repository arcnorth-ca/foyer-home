// Draws the real screens with sample data shaped like Matthew's house and saves them as
// PNGs in docs/screenshots (2000 x 1200, the tablet's own size). GitHub runs this on
// every push, so the pictures always match the code.
//
//   flutter test test/screenshots_test.dart
import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foyer_home/automations.dart';
import 'package:foyer_home/ha.dart';
import 'package:foyer_home/home.dart';
import 'package:foyer_home/pin.dart';
import 'package:foyer_home/main.dart' show foyerTheme;
import 'package:foyer_home/seasons.dart';
import 'package:foyer_home/settings.dart';
import 'package:foyer_home/setup.dart';
import 'package:foyer_home/report.dart';
import 'package:foyer_home/scenes.dart';
import 'package:foyer_home/stops.dart';
import 'package:foyer_home/store.dart';
import 'package:foyer_home/tiles.dart';
import 'package:foyer_home/update.dart';
import 'package:foyer_home/weatherfx.dart';

Future<void> _fonts() async {
  final jakarta = FontLoader('PlusJakartaSans');
  for (final w in ['ExtraLight', 'Light', 'Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold']) {
    jakarta.addFont(rootBundle.load('fonts/PlusJakartaSans-$w.ttf'));
  }
  await jakarta.load();
  final root = Platform.environment['FLUTTER_ROOT'] ?? '';
  final icons = File('$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
  if (icons.existsSync()) {
    final bytes = icons.readAsBytesSync();
    final loader = FontLoader('MaterialIcons')..addFont(Future.value(ByteData.view(bytes.buffer)));
    await loader.load();
  }
}

Ent _climate(String id, String name, double now, double target, {bool heat = false}) => Ent(id, 'heat', {
      'friendly_name': name,
      'current_temperature': now,
      'temperature': target,
      'hvac_action': heat ? 'heating' : 'idle',
      'min_temp': 5,
      'max_temp': 30,
      'target_temp_step': 0.5,
    });

Ent _light(String id, String name, {int? pct, List<int>? rgb}) => Ent(id, pct == null ? 'off' : 'on', {
      'friendly_name': name,
      'supported_color_modes': rgb == null ? ['brightness'] : ['hs'],
      if (pct != null) 'brightness': (pct * 255 / 100).round(),
      if (rgb != null) 'rgb_color': rgb,
    });

Ent _switch(String id, String name, bool on) => Ent(id, on ? 'on' : 'off', {'friendly_name': name});

Map<String, dynamic> _hiloEvent(DateTime preheat, DateTime start, DateTime end) => {
      'period': start.hour < 12 ? 'am' : 'pm',
      'phases': {
        'preheat_start': preheat.toIso8601String(),
        'preheat_end': start.toIso8601String(),
        'reduction_start': start.toIso8601String(),
        'reduction_end': end.toIso8601String(),
        'recovery_start': end.toIso8601String(),
        'recovery_end': end.add(const Duration(hours: 1)).toIso8601String(),
      },
    };

List<Fc> _days() {
  final t = DateTime.now();
  final d = DateTime(t.year, t.month, t.day, 12);
  return [
    Fc(d, 'cloudy', -4, -11, 20),
    Fc(d.add(const Duration(days: 1)), 'snowy', -7, -15, 80),
    Fc(d.add(const Duration(days: 2)), 'sunny', -2, -12, 0),
    Fc(d.add(const Duration(days: 3)), 'partlycloudy', -1, -8, 10),
  ];
}

List<Fc> _hours() {
  final t = DateTime.now();
  final h = DateTime(t.year, t.month, t.day, t.hour);
  const c = ['cloudy', 'cloudy', 'snowy', 'snowy', 'cloudy'];
  const temp = [-4.0, -5.0, -6.0, -6.0, -7.0];
  const rain = [10, 20, 60, 70, 30];
  return [for (var i = 0; i < 5; i++) Fc(h.add(Duration(hours: i + 1)), c[i], temp[i], null, rain[i])];
}

HaClient _house(Prefs prefs, {bool locked = true, int battery = 87, String hilo = 'scheduled'}) {
  final ha = HaClient(prefs);
  final ents = <Ent, String>{
    _climate('climate.main_bathroom_main_toilet', 'Main Bathroom Main Toilet', 21, 22, heat: true): 'main_bathroom',
    _climate('climate.master_bedroom_master_bedroom', 'Master Bedroom', 19.5, 20, heat: true): 'master_bedroom',
    _light('light.master_bedroom_master_bedroom', 'Master Bedroom'): 'master_bedroom',
    _climate('climate.tiff_room_tiff_room', 'Tiff Room', 20, 20): 'tiff_room',
    _light('light.tiff_room_tiff_room', 'Tiff Room', pct: 40): 'tiff_room',
    _climate('climate.office_office', 'Office', 18.5, 19, heat: true): 'office',
    _climate('climate.living_room_living_room', 'Living Room', 20.5, 21, heat: true): 'living_room',
    _light('light.living_room_living_room', 'Living Room', pct: 70): 'living_room',
    _switch('switch.living_room_tree', 'Living Room Tree', true): 'living_room',
    _switch('switch.living_room_village', 'Living Room Village', true): 'living_room',
    _switch('switch.fireplace_outlet_1', 'Fireplace 1', false): 'living_room',
    _switch('switch.fireplace_outlet_2', 'Fireplace 2', false): 'living_room',
    _switch('switch.piano_outlet_1', 'Piano 1', false): 'living_room',
    _switch('switch.piano_outlet_2', 'Piano 2', false): 'living_room',
    _switch('switch.dual_smart_plug_outlet_1', 'Smart Plug 1', false): 'living_room',
    _switch('switch.dual_smart_plug_outlet_2', 'Smart Plug 2', false): 'living_room',
    _light('light.kitchen_kitchen', 'Kitchen', pct: 100): 'kitchen',
    _climate('climate.bathroom_matt_toilet', 'Bathroom Matt Toilet', 20, 20): 'bathroom',
    _climate('climate.basement_tv_room', 'Basement TV Room', 19, 19): 'basement',
    _climate('climate.basement_training_room', 'Basement Training Room', 17.5, 18, heat: true): 'basement',
    _climate('climate.matt_bedroom_matt_room', 'Matt Bedroom Matt Room', 19, 20, heat: true): 'matt_bedroom',
    _light('light.matt_bedroom_bedroom_light', 'Matt Bedroom Bedroom Light', pct: 60, rgb: [140, 90, 255]): 'matt_bedroom',
    _light('light.matt_bedroom_bedroom_light_segment_1', 'Segment 1', pct: 60): 'matt_bedroom',
    _switch('switch.matt_bedroom_bedroom_light_music_mode', 'Music mode', false): 'matt_bedroom',
    _climate('climate.junk_room_junk_room', 'Junk Room', 18, 18): 'server_room',
    _light('light.junk_room_desk_bulb', 'Junk Room Desk Bulb'): 'server_room',
    _switch('switch.water_heater_water_heater', 'Water Heater', true): 'water_heater',
  };
  ha.debugLoad(
    floors: [
      Floor('up_stairs', 'Up Stairs', 1),
      Floor('main_floor', 'Main Floor', 0),
      Floor('basement', 'Basement', -1),
      Floor('sub_basement', 'Sub Basement', -2),
    ],
    areas: [
      Area('master_bedroom', 'Master Bedroom', 'up_stairs'),
      Area('tiff_room', 'Tiff Room', 'up_stairs'),
      Area('office', 'Office', 'up_stairs'),
      Area('main_bathroom', 'Main Bathroom', 'up_stairs'),
      Area('living_room', 'Living Room', 'main_floor'),
      Area('kitchen', 'Kitchen', 'main_floor'),
      Area('basement', 'Basement', 'basement'),
      Area('bathroom', 'Bathroom', 'basement'),
      Area('matt_bedroom', 'Matt Bedroom', 'sub_basement'),
      Area('water_heater', 'Water Heater', 'sub_basement'),
      Area('server_room', 'Server Room', 'sub_basement'),
    ],
    entityArea: {for (final e in ents.entries) e.key.id: e.value},
    // the Yale lock and its battery sensor, on the same device (as the August integration adds them)
    entityDevice: const {'lock.front_door': 'yale', 'sensor.front_door_battery': 'yale'},
    ents: [
      ...ents.keys,
      Ent('lock.front_door', locked ? 'locked' : 'unlocked', {'friendly_name': 'Front Door'}),
      Ent('sensor.defi_hilo', hilo, {
        'next_events': [
          if (hilo == 'reduction')
            _hiloEvent(DateTime.now().subtract(const Duration(hours: 3)), DateTime.now().subtract(const Duration(hours: 1)),
                DateTime.now().add(const Duration(hours: 2)))
          else
            () {
              final t = DateTime.now().add(const Duration(days: 1));
              return _hiloEvent(DateTime(t.year, t.month, t.day, 14), DateTime(t.year, t.month, t.day, 16),
                  DateTime(t.year, t.month, t.day, 20));
            }(),
        ],
      }),
      Ent('sensor.front_door_battery', '$battery', {
        'friendly_name': 'Front Door Battery',
        'device_class': 'battery',
        'unit_of_measurement': '%',
      }),
      Ent('weather.forecast_home', 'cloudy', {'temperature': -4, 'temperature_unit': '°C'}),
    ],
  );
  ha.debugForecast(days: _days(), hours: _hours());
  ha.debugAutomations(_automations());
  return ha;
}

/// Schedules made on the panel, and one made in Home Assistant ("Movie time").
List<(Ent, Map<String, dynamic>)> _automations() {
  final now = DateTime.now();
  String iso(DateTime d) => d.toUtc().toIso8601String();
  final today = DateTime(now.year, now.month, now.day);
  final lastSunday = today.subtract(Duration(days: now.weekday == 7 ? 7 : now.weekday));
  var n = 0;
  (Ent, Map<String, dynamic>) sched(String alias, String at, String entity, String action,
      {Map<String, dynamic>? data, List<String>? days, DateTime? ran, bool on = true}) {
    final id = 'foyer_${++n}';
    return (
      Ent('automation.sample_$n', on ? 'on' : 'off', {
        'id': id,
        'friendly_name': alias,
        if (ran != null) 'last_triggered': iso(ran),
      }),
      {
        'id': id,
        'alias': alias,
        'description': 'Made on Foyer Home',
        'triggers': [
          {'trigger': 'time', 'at': at}
        ],
        'conditions': [
          if (days != null) {'condition': 'time', 'weekday': days}
        ],
        'actions': [
          {'action': action, 'target': {'entity_id': entity}, if (data != null) 'data': data}
        ],
        'mode': 'single',
      },
    );
  }

  return [
    sched('Living Room Lights – On to 70% at 6:30 AM', '06:30:00', 'light.living_room_living_room', 'light.turn_on',
        data: {'brightness_pct': 70}, days: ['mon', 'tue', 'wed', 'thu', 'fri'], ran: today.add(const Duration(hours: 6, minutes: 30))),
    sched('Living Room Lights – Off at 11:00 PM', '23:00:00', 'light.living_room_living_room', 'light.turn_off',
        ran: today.subtract(const Duration(hours: 1))),
    sched('Living Room Thermostat – 18° at 10:00 PM', '22:00:00', 'climate.living_room_living_room', 'climate.set_temperature',
        data: {'temperature': 18}, days: ['sun', 'mon', 'tue', 'wed', 'thu'], ran: today.subtract(const Duration(hours: 2))),
    sched('Living Room Tree – On at 5:00 PM', '17:00:00', 'switch.living_room_tree', 'switch.turn_on', on: false),
    sched('Front Door – Lock at 11:00 PM', '23:00:00', 'lock.front_door', 'lock.lock', ran: today.subtract(const Duration(hours: 1))),
    (
      Ent('automation.movie_time', 'on', {
        'id': '1701',
        'friendly_name': 'Movie time',
        'last_triggered': iso(lastSunday.add(const Duration(hours: 20, minutes: 5))),
      }),
      {
        'id': '1701',
        'alias': 'Movie time',
        'triggers': [
          {'trigger': 'state', 'entity_id': 'media_player.living_room_tv', 'to': 'playing'}
        ],
        'conditions': [
          {'condition': 'state', 'entity_id': 'sun.sun', 'state': 'below_horizon'}
        ],
        'actions': [
          {
            'action': 'light.turn_on',
            'target': {
              'entity_id': ['light.living_room_living_room', 'light.kitchen_kitchen']
            },
            'data': {'brightness_pct': 15}
          },
          {
            'action': 'switch.turn_off',
            'target': {'entity_id': 'switch.living_room_tree'}
          },
        ],
        'mode': 'single',
      },
    ),
  ];
}

/// Someone else's house: no floors, °F, no weather, lock or Hilo, and things without a room.
HaClient _otherHouse(Prefs prefs) {
  final ha = HaClient(prefs)
    ..debugLoad(
      floors: [],
      areas: [Area('living', 'Living Room', null), Area('kitchen', 'Kitchen', null), Area('bedroom', 'Bedroom', null)],
      entityArea: {
        'light.living_room_lamp': 'living',
        'climate.living_room': 'living',
        'light.kitchen': 'kitchen',
        'light.bedroom': 'bedroom',
        'climate.bedroom': 'bedroom',
      },
      ents: [
        _light('light.living_room_lamp', 'Living Room Lamp', pct: 60),
        Ent('climate.living_room', 'heat', {
          'friendly_name': 'Living Room',
          'current_temperature': 68,
          'temperature': 70,
          'hvac_action': 'heating',
          'min_temp': 45,
          'max_temp': 95,
          'target_temp_step': 1,
        }),
        _light('light.kitchen', 'Kitchen', pct: 100),
        _light('light.bedroom', 'Bedroom'),
        Ent('climate.bedroom', 'heat', {
          'friendly_name': 'Bedroom',
          'current_temperature': 66,
          'temperature': 66,
          'hvac_action': 'idle',
          'min_temp': 45,
          'max_temp': 95,
          'target_temp_step': 1,
        }),
        _light('light.porch', 'Porch Light'), // not in a room
        _switch('switch.garage_heater', 'Garage Heater', false), // not in a room
      ],
    );
  ha.tempUnit = '°F';
  return ha;
}

/// A big house: seven floors, and a main floor with nine rooms.
HaClient _bigHouse(Prefs prefs) {
  final floors = [
    Floor('attic', 'Attic', 4),
    Floor('third', 'Third Floor', 3),
    Floor('second', 'Second Floor', 2),
    Floor('main', 'Main Floor', 1),
    Floor('basement', 'Basement', 0),
    Floor('garage', 'Garage', -1),
    Floor('cellar', 'Wine Cellar', -2),
  ];
  final areas = <Area>[];
  final where = <String, String>{};
  final ents = <Ent>[];
  var n = 0;
  void room(String floor, String name, {int lights = 2, bool climate = true, int plugs = 1}) {
    final id = 'a${++n}';
    areas.add(Area(id, name, floor));
    for (var i = 1; i <= lights; i++) {
      ents.add(_light('light.${id}_$i', '$name Light $i', pct: i.isOdd ? 80 : null));
      where['light.${id}_$i'] = id;
    }
    if (climate) {
      ents.add(_climate('climate.$id', name, 20.5, 21, heat: n.isEven));
      where['climate.$id'] = id;
    }
    for (var i = 1; i <= plugs; i++) {
      ents.add(_switch('switch.${id}_$i', '$name Plug $i', i == 1));
      where['switch.${id}_$i'] = id;
    }
  }

  room('attic', 'Attic', plugs: 0);
  room('third', 'Studio');
  room('third', 'Guest Room');
  room('second', 'Primary Bedroom', lights: 3);
  room('second', 'Kids Room');
  room('second', 'Bathroom', plugs: 0);
  for (final r in ['Living Room', 'Kitchen', 'Dining Room', 'Family Room', 'Office', 'Mudroom', 'Powder Room', 'Sunroom', 'Hallway']) {
    room('main', r, lights: 3, plugs: 2);
  }
  room('basement', 'Rec Room', lights: 4);
  room('basement', 'Laundry', climate: false);
  room('garage', 'Garage', climate: false, plugs: 3);
  room('cellar', 'Cellar', lights: 1);
  return HaClient(prefs)..debugLoad(floors: floors, areas: areas, entityArea: where, ents: ents);
}

Finder _tile(String entityId) => find.byWidgetPredicate(
    (w) => (w is LightTile && w.item.ent.id == entityId) || (w is ClimateTile && w.item.ent.id == entityId));

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 4; i++) {
    await t.pump(const Duration(milliseconds: 250));
  }
}

Prefs _prefs(String scene) => Prefs()
  ..url = 'http://192.168.2.20:8123'
  ..token = 'sample'
  ..scene = scene
  ..nightDim = false
  ..reportBattery = false
  ..loaded = true;

final _key = GlobalKey();

Future<void> _shot(WidgetTester tester, String name, Widget screen,
    {Future<void> Function()? then, Size size = const Size(2000, 1200), double dpr = 1.5}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = dpr;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(RepaintBoundary(
    key: _key,
    child: MaterialApp(debugShowCheckedModeBanner: false, theme: foyerTheme(), home: screen),
  ));
  // load the scenery photos for real (outside the test's pretend clock)
  await tester.runAsync(() async {
    for (final e in find.byType(Image).evaluate()) {
      await precacheImage((e.widget as Image).image, e);
    }
  });
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 500));
  }
  if (then != null) {
    await then();
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
  }
  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(_key));
  final png = await tester.runAsync(() async {
    final img = await boundary.toImage(pixelRatio: dpr);
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    return data!.buffer.asUint8List();
  });
  File('docs/screenshots/$name.png')
    ..createSync(recursive: true)
    ..writeAsBytesSync(png!);
  await tester.pumpWidget(const SizedBox()); // closes the screen and its timers
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await _fonts();
    kBattery.value = (82, false); // the tablet's battery, top left on the clock
  });

  testWidgets('clock', (t) async {
    final p = _prefs('lakeland');
    kUpdate.value = UpdateInfo('1.1.1', '', '', 0);
    addTearDown(() => kUpdate.value = null);
    kBattery.value = (76, true); // charging
    addTearDown(() => kBattery.value = (82, false));
    await _shot(t, 'clock', HomeScreen(prefs: p, ha: _house(p)));
  });

  testWidgets('forecast left', (t) async {
    final p = _prefs('meadow')..forecastSide = 'left';
    kUpdate.value = UpdateInfo('1.1.1', '', '', 0);
    addTearDown(() => kUpdate.value = null);
    await _shot(t, 'clock-forecast-left', HomeScreen(prefs: p, ha: _house(p)));
  });

  testWidgets('forecast under the time', (t) async {
    final p = _prefs('volcano')..forecastSide = 'under';
    await _shot(t, 'clock-forecast-under', HomeScreen(prefs: p, ha: _house(p)));
  });

  testWidgets('main floor', (t) async {
    final p = _prefs('lakeland');
    await _shot(t, 'main-floor', HomeScreen(prefs: p, ha: _house(p), startWithControls: true, floorId: 'main_floor'));
  });

  testWidgets('panel automations', (t) async {
    final p = _prefs('lakeland');
    await _shot(t, 'panel-automations', HomeScreen(prefs: p, ha: _house(p), startWithControls: true, floorId: 'main_floor'),
        then: () async {
      await t.longPress(_tile('light.living_room_living_room'));
    });
  });

  testWidgets('panel schedule', (t) async {
    final p = _prefs('lakeland');
    await _shot(t, 'panel-schedule', HomeScreen(prefs: p, ha: _house(p), startWithControls: true, floorId: 'main_floor'),
        then: () async {
      await t.longPress(_tile('light.living_room_living_room'));
      await _settle(t);
      await t.tap(find.text('On to 70% at 6:30 AM'));
    });
  });

  testWidgets('panel new schedule', (t) async {
    final p = _prefs('lakeland');
    await _shot(t, 'panel-new-schedule', HomeScreen(prefs: p, ha: _house(p), startWithControls: true, floorId: 'main_floor'),
        then: () async {
      await t.longPress(_tile('climate.living_room_living_room'));
      await _settle(t);
      await t.tap(find.text('21° at 6:30 AM on weekdays'));
    });
  });

  testWidgets('panel made in Home Assistant', (t) async {
    final p = _prefs('lakeland');
    await _shot(t, 'panel-home-assistant', HomeScreen(prefs: p, ha: _house(p), startWithControls: true, floorId: 'main_floor'),
        then: () async {
      await t.longPress(_tile('light.living_room_living_room'));
      await _settle(t);
      await t.tap(find.text('Movie time'));
    });
  });

  testWidgets('lock panel on the clock', (t) async {
    final p = _prefs('lakeland');
    await _shot(t, 'panel-lock', HomeScreen(prefs: p, ha: _house(p)), then: () async {
      await t.longPress(find.byType(LockBadge));
    });
  });

  testWidgets('panel controls', (t) async {
    final p = _prefs('lakeland');
    await _shot(t, 'panel-controls', HomeScreen(prefs: p, ha: _house(p), startWithControls: true, floorId: 'main_floor'),
        then: () async {
      await t.longPress(_tile('light.living_room_living_room'));
      await _settle(t);
      await t.tap(find.text('Controls'));
    });
  });

  testWidgets('rain on the clock', (t) async {
    final p = _prefs('lakeland');
    kWeatherPreview.value = FxKind.rain;
    addTearDown(() => kWeatherPreview.value = null);
    await _shot(t, 'clock-rain', HomeScreen(prefs: p, ha: _house(p)));
  });

  testWidgets('snow on the clock', (t) async {
    final p = _prefs('matterhorn');
    kWeatherPreview.value = FxKind.snow;
    addTearDown(() => kWeatherPreview.value = null);
    await _shot(t, 'clock-snow', HomeScreen(prefs: p, ha: _house(p)));
  });

  test("Home Assistant's weather picks the effect", () {
    expect(fxFor('rainy'), FxKind.rain);
    expect(fxFor('pouring'), FxKind.pour);
    expect(fxFor('lightning-rainy'), FxKind.storm);
    expect(fxFor('snowy'), FxKind.snow);
    expect(fxFor('snowy-rainy'), FxKind.sleet);
    expect(fxFor('fog'), FxKind.fog);
    expect(fxFor('sunny'), FxKind.none);
    expect(fxFor(null), FxKind.none);
  });

  testWidgets('pin to unlock', (t) async {
    forgetPin();
    final p = _prefs('lakeland')..pin = '1234';
    await _shot(t, 'pin-unlock', HomeScreen(prefs: p, ha: _house(p)), then: () async {
      await t.tap(find.byType(LockBadge));
      await t.pump(const Duration(milliseconds: 300));
      await t.tap(find.descendant(of: find.byType(PinPad), matching: find.text('1')));
      await t.tap(find.descendant(of: find.byType(PinPad), matching: find.text('2')));
    });
  });

  testWidgets('battery off', (t) async {
    final p = _prefs('matterhorn')..showBattery = false;
    await _shot(t, 'clock-no-battery', HomeScreen(prefs: p, ha: _house(p)));
  });

  testWidgets('settings pin', (t) async {
    forgetPin();
    final p = _prefs('lakeland')..pin = '1234';
    await _shot(t, 'settings-pin', SettingsScreen(prefs: p, ha: _house(p), topic: SettingsScreen.pinTopic));
  });

  testWidgets('report a problem', (t) async {
    final p = _prefs('lakeland');
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      kChannel,
      (call) async => call.method == 'deviceInfo'
          ? {'manufacturer': 'LincPlus', 'model': 'T3', 'release': '14', 'sdk': 34}
          : null,
    );
    addTearDown(() => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(kChannel, null));
    kLog
      ..clear()
      ..add('12-04 22:03:11  Connected to Home Assistant 2026.12.1')
      ..add('12-04 23:41:52  Lost the connection to Home Assistant')
      ..add('12-04 23:41:56  Connected to Home Assistant 2026.12.1')
      ..add('12-04 23:44:20  light.turn_on failed: Lost the connection to Home Assistant.');
    final ha = _house(p)..haVersion = '2026.12.1';
    await _shot(t, 'report', SettingsScreen(prefs: p, ha: ha, topic: 7), then: () async {
      await t.tap(find.text('Report a problem'));
      await t.pump(const Duration(milliseconds: 300));
      await t.enterText(find.byType(TextField), 'The lock badge stayed red after I locked the door');
    });
  });

  void fakeStop() {
    kStops
      ..clear()
      ..add(Stop(DateTime.now().subtract(const Duration(hours: 9, minutes: 20)), 'froze and Android closed it',
          'Input dispatching timed out',
          trace: '"main" prio=5 tid=1 Native\n  at android.os.MessageQueue.nativePollOnce(Native method)\n'
              '  at io.flutter.embedding.engine.FlutterJNI.nativeSurfaceChanged',
          memoryMb: 412))
      ..add(Stop(DateTime.now().subtract(const Duration(days: 3, hours: 2)), 'was closed by Android to free memory', '',
          memoryMb: 655));
    kLastRunStopped = true;
    kPrevLog = ['12-06 02:51:10  Lost the connection to Home Assistant', '12-06 02:51:14  Connected to Home Assistant 2026.12.1'];
    kIsHome.value = false;
  }

  void clearStops() {
    kStops.clear();
    kLastRunStopped = false;
    kPrevLog = const [];
    kIsHome.value = null;
  }

  testWidgets('about, after it stopped', (t) async {
    final p = _prefs('lakeland');
    fakeStop();
    addTearDown(clearStops);
    await _shot(t, 'settings-about-stopped', SettingsScreen(prefs: p, ha: _house(p), topic: 7));
  });

  testWidgets('tablet, the home screen', (t) async {
    final p = _prefs('lakeland');
    kIsHome.value = true;
    addTearDown(() => kIsHome.value = null);
    await _shot(t, 'settings-tablet-home', SettingsScreen(prefs: p, ha: _house(p), topic: 3));
  });

  test('the report says why it stopped, and what came just before', () async {
    final p = Prefs()
      ..url = 'http://192.168.2.10:8123'
      ..token = 'eyJhbGciOiJIUzI1NiJ9.secret.token'
      ..loaded = true;
    fakeStop();
    final text = await buildReport(HaClient(p), 'test');
    clearStops();
    expect(text, contains('froze and Android closed it (Input dispatching timed out), using 412 MB'));
    expect(text, contains('was closed by Android to free memory, using 655 MB'));
    expect(text, contains('nativePollOnce'));
    expect(text, contains('Just before it stopped:'));
    expect(text, contains('Home screen: another app'));
  });

  // the keyboard takes the bottom ~55% of the screen (as on the tablet): the dialog sits above it
  testWidgets('renaming with the keyboard up', (t) async {
    final p = _prefs('lakeland');
    await _shot(t, 'keyboard-rename', HomeScreen(prefs: p, ha: _house(p), startWithControls: true), then: () async {
      t.view.viewInsets = const FakeViewPadding(bottom: 660);
      unawaited(askText(t.element(find.byType(HomeScreen)), 'Name on the panel', 'Lights', hint: 'Lights'));
    });
  });

  testWidgets('report a problem with the keyboard up', (t) async {
    final p = _prefs('lakeland');
    await _shot(t, 'keyboard-report', SettingsScreen(prefs: p, ha: _house(p), topic: 7), then: () async {
      t.view.viewInsets = const FakeViewPadding(bottom: 660);
      await t.tap(find.text('Report a problem'));
    });
  });

  testWidgets('a house without floors, in °F', (t) async {
    final p = _prefs('meadow');
    await _shot(t, 'other-house-clock', HomeScreen(prefs: p, ha: _otherHouse(p)));
  });

  testWidgets('a house without floors, the rooms', (t) async {
    final p = _prefs('meadow');
    await _shot(t, 'other-house-rooms', HomeScreen(prefs: p, ha: _otherHouse(p), startWithControls: true));
  });

  testWidgets('a big house, the clock', (t) async {
    final p = _prefs('volcano');
    await _shot(t, 'big-house-clock', HomeScreen(prefs: p, ha: _bigHouse(p)));
  });

  testWidgets('a big house, the main floor', (t) async {
    final p = _prefs('volcano');
    await _shot(t, 'big-house-main', HomeScreen(prefs: p, ha: _bigHouse(p), startWithControls: true, floorId: 'main'));
  });

  test('things without a room still show, in "No room"', () {
    final p = _prefs('meadow');
    final house = _otherHouse(p).house();
    expect(house.length, 1);
    expect(house.first.floor.name, 'Home');
    final none = house.first.rooms.firstWhere((r) => r.area.id == kNoRoomId);
    expect(none.items.map((i) => i.ent.id), containsAll(['light.porch', 'switch.garage_heater']));
  });

  test('thermostat ideas follow the unit', () {
    final item = Item(Ent('climate.x', 'heat', {'temperature': 70}), Kind.climate, 'Thermostat');
    final f = ideasFor(item, [], fahrenheit: true).map((i) => i.$2.temp).toList();
    expect(f, [64, 70]);
    final c = ideasFor(item, []).map((i) => i.$2.temp).toList();
    expect(c, [18, 21]);
  });

  test('the report never has the tokens or a remote address', () async {
    final p = Prefs()
      ..url = 'https://abcdef123456.ui.nabu.casa'
      ..token = 'eyJhbGciOiJIUzI1NiJ9.secret.token'
      ..githubToken = 'github_pat_SECRET123456'
      ..loaded = true;
    kLog
      ..clear()
      ..add('Connecting failed: https://abcdef123456.ui.nabu.casa eyJhbGciOiJIUzI1NiJ9.secret.token');
    final text = await buildReport(HaClient(p), 'test');
    expect(text.contains('eyJhbGciOiJIUzI1NiJ9.secret.token'), isFalse);
    expect(text.contains('github_pat_SECRET123456'), isFalse);
    expect(text.contains('abcdef123456.ui.nabu.casa'), isFalse);
    expect(text, contains('remote'));
    kLog.clear();
  });

  test('schedules go to Home Assistant and come back the same', () {
    final cases = [
      Schedule(entity: 'light.kitchen', act: Act.on, minutes: 390, days: {1, 2, 3, 4, 5}, brightness: 70),
      Schedule(entity: 'light.kitchen', act: Act.off, minutes: 1380),
      Schedule(entity: 'switch.tree', act: Act.on, minutes: 1020, days: {6, 7}),
      Schedule(entity: 'climate.office', act: Act.temp, minutes: 1320, temp: 18.5),
      Schedule(entity: 'lock.front_door', act: Act.lock, minutes: 1380),
      Schedule(entity: 'lock.front_door', act: Act.unlock, minutes: 420, days: {1}),
    ];
    for (final s in cases) {
      final back = fromConfig(toConfig(s, 'x'));
      expect(back, isNotNull, reason: '${s.entity} ${s.act}');
      expect(back!.sameAs(s), isTrue, reason: '${s.entity} ${s.act}');
    }
    expect(toConfig(cases.first, 'x')['conditions'], [
      {
        'condition': 'time',
        'weekday': ['mon', 'tue', 'wed', 'thu', 'fri']
      }
    ]);
    expect(toConfig(cases[1], 'x')['conditions'], isEmpty);
  });

  test("reads Home Assistant's older format", () {
    final s = fromConfig({
      'alias': 'a',
      'trigger': {'platform': 'time', 'at': '07:15'},
      'action': [
        {'service': 'light.turn_on', 'entity_id': 'light.kitchen', 'data': {'brightness_pct': 40}, 'metadata': {}}
      ],
    });
    expect(s?.minutes, 435);
    expect(s?.brightness, 40);
    expect(s?.days.length, 7);
  });

  test('more than a schedule stays in Home Assistant', () {
    Map<String, dynamic> timed(List<Map<String, dynamic>> actions) => {
          'alias': 'm',
          'triggers': [
            {'trigger': 'time', 'at': '07:00:00'}
          ],
          'actions': actions,
        };
    expect(
        fromConfig({
          'alias': 'm',
          'triggers': [
            {'trigger': 'state', 'entity_id': 'x.y', 'to': 'on'}
          ],
          'actions': [
            {'action': 'light.turn_on', 'target': {'entity_id': 'light.kitchen'}}
          ],
        }),
        isNull);
    expect(
        fromConfig(timed([
          {'action': 'light.turn_on', 'target': {'entity_id': 'light.kitchen'}},
          {'action': 'light.turn_on', 'target': {'entity_id': 'light.office'}},
        ])),
        isNull);
    expect(
        fromConfig(timed([
          {
            'action': 'light.turn_on',
            'target': {'entity_id': 'light.kitchen'},
            'data': {'rgb_color': [255, 0, 0]}
          },
        ])),
        isNull);
    expect(
        fromConfig(timed([
          {'action': 'climate.turn_on', 'target': {'entity_id': 'climate.office'}},
        ])),
        isNull);
  });

  test('schedules in words', () {
    final s = Schedule(entity: 'light.x', act: Act.on, minutes: 390, days: {1, 2, 3, 4, 5}, brightness: 70);
    expect(sentence(s, 'Living Room Lights', false), 'On weekdays at 6:30 AM, turn the Living Room Lights on to 70%.');
    expect(shortTitle(s, false), 'On to 70% at 6:30 AM');
    s.name = autoName(s, 'Living Room Lights', false);
    expect(displayName(s, 'Living Room Lights', false), 'On to 70% at 6:30 AM');
    expect(daysShort({1, 3, 5}), 'Mon, Wed, Fri');
    expect(sentence(Schedule(entity: 'lock.f', act: Act.lock, minutes: 1380, days: {6}), 'Front Door', true),
        'On Saturdays at 23:00, lock the Front Door.');
  });

  testWidgets('up stairs', (t) async {
    final p = _prefs('matterhorn');
    await _shot(t, 'up-stairs', HomeScreen(prefs: p, ha: _house(p), startWithControls: true, floorId: 'up_stairs'));
  });

  testWidgets('basement', (t) async {
    final p = _prefs('mistforest');
    await _shot(t, 'basement', HomeScreen(prefs: p, ha: _house(p), startWithControls: true, floorId: 'basement'));
  });

  testWidgets('sub basement', (t) async {
    final p = _prefs('starlake');
    await _shot(t, 'sub-basement', HomeScreen(prefs: p, ha: _house(p), startWithControls: true, floorId: 'sub_basement'));
  });

  testWidgets('night clock', (t) async {
    final p = _prefs('badlands')..forecast = 'hourly';
    // unlocked with a low battery (the red badge), during a Hilo challenge, with the hourly forecast
    kBattery.value = (14, false); // and the tablet's battery low too
    addTearDown(() => kBattery.value = (82, false));
    await _shot(t, 'clock-night', HomeScreen(prefs: p, ha: _house(p, locked: false, battery: 15, hilo: 'reduction')));
  });

  testWidgets('christmas', (t) async {
    final p = _prefs('mistforest');
    kSeasonPreview.value = Season.christmas;
    addTearDown(() => kSeasonPreview.value = null);
    await _shot(t, 'clock-christmas', HomeScreen(prefs: p, ha: _house(p)));
  });

  test('the clock fits under the greeting, on the screen, and the scenery tucks in only a little', () {
    for (final sc in kPhotoScenes.values) {
      for (final minTop in [60.0, 100.0, 178.0]) {
        for (final maxSize in [400.0, 330.0, 220.0]) {
          final c = placeClock(sc, minTop: minTop, maxSize: maxSize);
          final what = '${sc.name}, below $minTop, at most $maxSize';
          expect(c.size, lessThanOrEqualTo(maxSize + 0.01), reason: what);
          expect(clockTop(c.size, c.baseline), greaterThanOrEqualTo(minTop - 0.01), reason: what);
          expect(c.baseline, lessThanOrEqualTo(kLowestClock + 0.01), reason: what);
          if (c.front) expect(c.baseline, lessThanOrEqualTo(min(max(sc.depth, sc.baseline), kLowestClock) + 0.01), reason: what);
          // never much smaller than the screen allows, on a landscape tablet
          if (maxSize == 400 && minTop <= 100) expect(c.size, greaterThanOrEqualTo(360), reason: what);
        }
      }
    }
    // at Christmas the badlands' rock goes behind the clock rather than the clock shrinking
    final xmas = placeClock(kPhotoScenes['badlands']!, minTop: 178, maxSize: 400);
    expect(xmas.front, isFalse);
    expect(xmas.size, 400);
  });

  // 1.4: every scene, so the clock can be checked on each photo
  for (final name in kSceneOrder) {
    testWidgets('scene $name', (t) async {
      final p = _prefs(name);
      await _shot(t, 'scene-$name', HomeScreen(prefs: p, ha: _house(p)));
    });
  }

  testWidgets('christmas on the lake (the clock slides down under the lights)', (t) async {
    final p = _prefs('lakeland');
    kSeasonPreview.value = Season.christmas;
    addTearDown(() => kSeasonPreview.value = null);
    await _shot(t, 'scene-christmas-lakeland', HomeScreen(prefs: p, ha: _house(p)));
  });

  testWidgets('christmas in the badlands (the rock goes behind)', (t) async {
    final p = _prefs('badlands')..forecastSide = 'left';
    kSeasonPreview.value = Season.christmas;
    addTearDown(() => kSeasonPreview.value = null);
    await _shot(t, 'scene-christmas-badlands', HomeScreen(prefs: p, ha: _house(p)));
  });

  testWidgets('portrait', (t) async {
    final p = _prefs('lakeland');
    await _shot(t, 'scene-portrait', HomeScreen(prefs: p, ha: _house(p)), size: const Size(1200, 2000));
  });

  testWidgets('portrait, forecast under the time', (t) async {
    final p = _prefs('volcano')..forecastSide = 'under';
    await _shot(t, 'scene-portrait-under', HomeScreen(prefs: p, ha: _house(p)), size: const Size(1200, 2000));
  });

  testWidgets('a 4:3 tablet, 24-hour clock', (t) async {
    final p = _prefs('badlands')..clock24 = true;
    await _shot(t, 'scene-4x3', HomeScreen(prefs: p, ha: _house(p)), size: const Size(2048, 1536), dpr: 2);
  });

  testWidgets('settings', (t) async {
    final p = _prefs('lakeland');
    await _shot(t, 'settings', SettingsScreen(prefs: p, ha: _house(p)));
  });

  testWidgets('settings updates', (t) async {
    final p = _prefs('lakeland');
    kVersion.value = '1.1.0';
    kUpdate.value = UpdateInfo('1.1.1', '', '**Added**\n- An example of what the next update brings.', 0);
    addTearDown(() {
      kUpdate.value = null;
      kVersion.value = '';
    });
    await _shot(t, 'settings-updates', SettingsScreen(prefs: p, ha: _house(p), topic: SettingsScreen.updatesTopic));
  });

  testWidgets('settings tablet', (t) async {
    final p = _prefs('lakeland');
    await _shot(t, 'settings-tablet', SettingsScreen(prefs: p, ha: _house(p), topic: 3));
  });

  testWidgets('settings panel', (t) async {
    final p = _prefs('lakeland');
    await _shot(t, 'settings-panel', SettingsScreen(prefs: p, ha: _house(p), topic: 1));
  });

  testWidgets('setup', (t) async {
    final p = Prefs()..loaded = true;
    await _shot(t, 'setup', SetupScreen(prefs: p, ha: HaClient(p)));
  });

  testWidgets('setup connect', (t) async {
    final p = Prefs()..loaded = true;
    await _shot(t, 'setup-connect', SetupScreen(prefs: p, ha: HaClient(p), step: 1));
  });

  testWidgets('setup scan', (t) async {
    final p = Prefs()..loaded = true;
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      kChannel,
      (call) async => call.method == 'cameras' ? {'front': true, 'back': true} : null,
    );
    addTearDown(() => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(kChannel, null));
    await _shot(t, 'setup-scan', SetupScreen(prefs: p, ha: HaClient(p), step: 1), then: () async {
      await t.tap(find.text('Scan QR code'));
    });
  });

  test('reads the token from a QR code', () {
    const jwt = 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJhYmNkZWYxMjM0NTYifQ.Xk2mJ3s8dQe0wZr7Lp_aB-cD9fG';
    expect(readQr(jwt).token, jwt);
    expect(readQr('  $jwt\n').token, jwt);
    expect(readQr('{"token":"$jwt"}').token, jwt);
    expect(readQr('http://192.168.2.20:8123').url, 'http://192.168.2.20:8123');
    expect(readQr('http://192.168.2.20:8123').token, isNull);
    expect(readQr('hello there').token, isNull);
  });
}
