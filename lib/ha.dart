// Home Assistant: one WebSocket that stays open. Reads floors, rooms (areas), devices and
// entities, keeps every state live, and sends your taps back as actions.
//
// Docs: https://developers.home-assistant.io/docs/api/websocket
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'store.dart';

/// What a tile controls. The order is the order inside a room.
enum Kind { climate, light, plug, lock }

extension KindLabel on Kind {
  String get label => switch (this) {
        Kind.climate => 'Climate',
        Kind.light => 'Lights',
        Kind.plug => 'Plugs',
        Kind.lock => 'Locks',
      };
}

Kind? kindOf(String id) {
  final dot = id.indexOf('.');
  if (dot < 0) return null;
  return switch (id.substring(0, dot)) {
    'light' => Kind.light,
    'climate' => Kind.climate,
    'switch' => Kind.plug,
    'lock' => Kind.lock,
    _ => null,
  };
}

class Floor {
  Floor(this.id, this.name, this.level);
  final String id;
  final String name;
  final int? level;
}

class Area {
  Area(this.id, this.name, this.floorId);
  final String id;
  final String name;
  final String? floorId;
}

/// What Home Assistant's entity registry says about one entity.
class RegEntry {
  RegEntry({this.deviceId, this.areaId, this.hidden = false, this.disabled = false, this.category});
  final String? deviceId;
  final String? areaId;
  final bool hidden;
  final bool disabled;
  final String? category;
}

/// One entity and its live state.
class Ent {
  Ent(this.id, this.state, this.attrs);
  final String id;
  String state;
  Map<String, dynamic> attrs;

  String get domain => id.substring(0, id.indexOf('.'));
  bool get on => state == 'on';
  bool get unavailable => state == 'unavailable' || state == 'unknown';
  String get friendly =>
      (attrs['friendly_name'] as String?)?.trim() ?? id.substring(id.indexOf('.') + 1).replaceAll('_', ' ');

  // lights
  int get brightnessPct {
    if (!on) return 0;
    final b = attrs['brightness'];
    if (b is! num) return 100;
    return (b / 255 * 100).round().clamp(1, 100);
  }

  bool get dimmable {
    final modes = attrs['supported_color_modes'];
    if (modes is List && modes.isNotEmpty) return modes.any((m) => m != 'onoff');
    return attrs.containsKey('brightness');
  }

  bool get hasColor {
    final modes = attrs['supported_color_modes'];
    return modes is List && modes.any((m) => const ['hs', 'rgb', 'rgbw', 'rgbww', 'xy'].contains(m));
  }

  List<int>? get rgb {
    final c = attrs['rgb_color'];
    if (c is List && c.length >= 3) return [for (final v in c.take(3)) (v as num).toInt()];
    return null;
  }

  // thermostats
  double? get current => (attrs['current_temperature'] as num?)?.toDouble();
  double? get target => (attrs['temperature'] as num?)?.toDouble();
  double get step => (attrs['target_temp_step'] as num?)?.toDouble() ?? 0.5;
  double get minT => (attrs['min_temp'] as num?)?.toDouble() ?? 5;
  double get maxT => (attrs['max_temp'] as num?)?.toDouble() ?? 30;
  bool get heating {
    final a = attrs['hvac_action'];
    if (a is String) return a == 'heating';
    final t = target, c = current;
    return state != 'off' && t != null && c != null && t > c + 0.2;
  }

  // locks
  bool get locked => state == 'locked';
}

/// An automation in Home Assistant: its entity, the config it was saved with (when Home
/// Assistant hands it over), and the things on the panel it touches.
class Automation {
  Automation(this.entityId, this.configId, this.config, this.touches);
  final String entityId; // automation.x ("pending.<id>" just after saving, until it shows up)
  final String? configId;
  final Map<String, dynamic>? config;
  final Set<String> touches;
}

/// A tile on the panel.
class Item {
  Item(this.ent, this.kind, this.name);
  final Ent ent;
  final Kind kind;
  final String name;
}

/// A room card.
class Room {
  Room(this.area, this.items);
  final Area area;
  final List<Item> items;

  double? get temp {
    for (final i in items) {
      final c = i.ent.current;
      if (i.kind == Kind.climate && c != null) return c;
    }
    return null;
  }
}

/// A floor tab.
class FloorView {
  FloorView(this.floor, this.rooms);
  final Floor floor;
  final List<Room> rooms;

  Iterable<Item> get items => rooms.expand((r) => r.items);
  Iterable<Ent> get lights => items.where((i) => i.kind == Kind.light).map((i) => i.ent);
  int get lightsOn => lights.where((e) => e.on).length;
  Set<Kind> get kinds => {for (final i in items) i.kind};

  double? get temp {
    final t = [
      for (final i in items)
        if (i.kind == Kind.climate && i.ent.current != null) i.ent.current!
    ];
    if (t.isEmpty) return null;
    return t.reduce((a, b) => a + b) / t.length;
  }
}

/// One step of the weather forecast (a day or an hour).
class Fc {
  Fc(this.time, this.condition, this.temp, this.low, this.rain);
  final DateTime time;
  final String condition;
  final double? temp;
  final double? low;
  final int? rain; // chance of rain or snow, %
}

/// The next Hilo challenge, from the Hilo integration's challenge sensor (sensor.defi_hilo):
/// its state (scheduled, appreciation, pre_cold, pre_heat, reduction, recovery) and the times
/// from next_events.
class HiloChallenge {
  HiloChallenge(this.state, this.preheat, this.start, this.end, this.recoveryEnd);
  final String state;
  final DateTime? preheat;
  final DateTime start;
  final DateTime end;
  final DateTime? recoveryEnd;
}

enum Link { off, connecting, live, badToken, failed }

class HaError implements Exception {
  HaError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// "http://192.168.1.10:8123" from whatever was typed.
String normBase(String typed) {
  var u = typed.trim();
  while (u.endsWith('/')) {
    u = u.substring(0, u.length - 1);
  }
  if (!u.contains('://')) u = 'http://$u';
  if (!RegExp(r'://[^/]+:\d+').hasMatch(u) && u.startsWith('http://')) u = '$u:8123';
  return u;
}

String _wsUrl(String typed) => '${normBase(typed).replaceFirst(RegExp(r'^http'), 'ws')}/api/websocket';

String friendlyError(Object e) {
  if (e is HaError) return e.message;
  if (e is TimeoutException) return "Home Assistant didn't answer in time.";
  if (e is HandshakeException) return 'The secure (https) connection failed. Try the http:// address.';
  if (e is WebSocketException) {
    return "Something answered at that address, but it isn't Home Assistant. Check the port (usually 8123).";
  }
  if (e is SocketException) {
    return "Can't reach Home Assistant at that address. Check it, and that the tablet is on your Wi-Fi.";
  }
  return '$e';
}

bool _autoHidden(String id, RegEntry? r) {
  if (r != null && (r.hidden || r.disabled || r.category != null)) return true;
  if (id.contains('segment')) return true; // Govee strip segments
  if (id.startsWith('switch.') && id.contains('music_mode')) return true; // Govee music mode
  return false;
}

/// The room things without one are put in.
const kNoRoomId = '_noroom';

/// A room's name for sentences and the item panel ('' for "No room").
String roomName(Area a) => a.id == kNoRoomId ? '' : a.name;

/// Whether Foyer Home leaves this out by itself (light segments, music modes, hidden or disabled ones, …).
bool autoHiddenId(String id) => _autoHidden(id, null);

class HaClient extends ChangeNotifier {
  HaClient(this.prefs);
  final Prefs prefs;

  Link link = Link.off;
  String error = '';

  /// Home Assistant's temperature unit ('°C' or '°F') and version, from its config.
  String tempUnit = '°C';
  String haVersion = '';
  bool get fahrenheit => tempUnit.contains('F');

  final List<Floor> floors = [];
  final Map<String, Area> areas = {};
  final Map<String, String?> _deviceArea = {};
  final Map<String, RegEntry> _reg = {};
  final Map<String, Ent> states = {};
  final List<Fc> daily = [];
  final List<Fc> hourly = [];
  final Map<int, String> _forecastSubs = {}; // subscription id -> 'daily' / 'hourly'

  /// Every automation, by its entity id; [automationsLoaded] once they've been read.
  final Map<String, Automation> automations = {};
  bool automationsLoaded = false;
  Timer? _autoTimer;

  WebSocket? _ws;
  final Set<WebSocket> _gone = {};
  int _nextId = 1;
  final Map<int, Completer<dynamic>> _waiting = {};
  Timer? _retry, _regTimer, _bumpTimer;
  int _tries = 0;
  bool _closing = false;

  // ---------------------------------------------------------------- connection

  Future<void> start() async {
    _closing = false;
    await _connect();
  }

  Future<void> stop() async {
    _closing = true;
    _retry?.cancel();
    final ws = _ws;
    _ws = null;
    await ws?.close();
    link = Link.off;
    notifyListeners();
  }

  Future<void> restart() async {
    await stop();
    _tries = 0;
    await start();
  }

  Future<void> _connect() async {
    if (!prefs.configured || _ws != null) return;
    link = Link.connecting;
    notifyListeners();
    try {
      final ws = await WebSocket.connect(_wsUrl(prefs.url)).timeout(const Duration(seconds: 12));
      ws.pingInterval = const Duration(seconds: 25);
      _ws = ws;
      final authed = Completer<bool>();
      ws.listen(
        (raw) => _onMessage(raw, authed),
        onDone: () => _lost(ws),
        onError: (Object _) => _lost(ws),
        cancelOnError: true,
      );
      final ok = await authed.future.timeout(const Duration(seconds: 15));
      if (!ok) {
        link = Link.badToken;
        error = 'Home Assistant turned down the access token. Make a new one and add it in Settings.';
        logLine('Home Assistant turned down the access token');
        _closing = true;
        _ws = null;
        await ws.close();
        notifyListeners();
        return;
      }
      _tries = 0;
      try {
        final cfg = await _send({'type': 'get_config'});
        if (cfg is Map) {
          tempUnit = '${(cfg['unit_system'] as Map?)?['temperature'] ?? '°C'}';
          haVersion = '${cfg['version'] ?? ''}';
        }
      } catch (_) {}
      await _loadAll();
      await _send({'type': 'subscribe_events', 'event_type': 'state_changed'});
      for (final t in const [
        'area_registry_updated',
        'floor_registry_updated',
        'device_registry_updated',
        'entity_registry_updated',
      ]) {
        _send({'type': 'subscribe_events', 'event_type': t}).catchError((Object _) => null);
      }
      _subscribeForecasts();
      link = Link.live;
      error = '';
      logLine('Connected to Home Assistant${haVersion.isEmpty ? '' : ' $haVersion'}');
      notifyListeners();
      unawaited(_loadAutomations());
    } catch (e) {
      error = friendlyError(e);
      logLine('Connecting failed: $e');
      final ws = _ws;
      if (ws != null) {
        _lost(ws);
      } else {
        _scheduleRetry();
      }
    }
  }

  void _lost(WebSocket which) {
    if (!_gone.add(which)) return; // already handled (onError and onDone both come)
    if (_gone.length > 40) _gone.remove(_gone.first);
    which.close();
    if (_ws != null && !identical(_ws, which)) return; // an old socket closing late
    _ws = null;
    for (final c in _waiting.values) {
      if (!c.isCompleted) c.completeError(HaError('Lost the connection to Home Assistant.'));
    }
    _waiting.clear();
    if (_closing || link == Link.badToken) return;
    logLine('Lost the connection to Home Assistant');
    _scheduleRetry();
  }

  void _scheduleRetry() {
    if (_closing) return;
    link = Link.failed;
    if (error.isEmpty) error = 'Lost the connection to Home Assistant. Trying again…';
    notifyListeners();
    _retry?.cancel();
    final secs = min(60, 2 << min(_tries, 5)); // 2, 4, 8 … up to a minute
    _tries++;
    _retry = Timer(Duration(seconds: secs), _connect);
  }

  /// Try now instead of waiting for the next attempt.
  void retryNow() {
    if (link == Link.live || link == Link.connecting) return;
    _retry?.cancel();
    _closing = false;
    _connect();
  }

  void _onMessage(dynamic raw, Completer<bool> authed) {
    dynamic msg;
    try {
      msg = jsonDecode(raw as String);
    } catch (_) {
      return;
    }
    if (msg is List) {
      for (final m in msg) {
        if (m is Map<String, dynamic>) _handle(m, authed);
      }
    } else if (msg is Map<String, dynamic>) {
      _handle(msg, authed);
    }
  }

  void _handle(Map<String, dynamic> m, Completer<bool> authed) {
    final type = m['type'];
    if (type == 'auth_required') {
      _ws?.add(jsonEncode({'type': 'auth', 'access_token': prefs.token.trim()}));
    } else if (type == 'auth_ok') {
      if (!authed.isCompleted) authed.complete(true);
    } else if (type == 'auth_invalid') {
      if (!authed.isCompleted) authed.complete(false);
    } else if (type == 'result') {
      final c = _waiting.remove(m['id']);
      if (c == null || c.isCompleted) return;
      if (m['success'] == true) {
        c.complete(m['result']);
      } else {
        final err = m['error'];
        c.completeError(HaError(err is Map ? '${err['message'] ?? 'Home Assistant said no.'}' : 'Home Assistant said no.'));
      }
    } else if (type == 'event') {
      final ev = m['event'];
      final fc = _forecastSubs[m['id']];
      if (fc != null) {
        if (ev is Map) _onForecast(fc, ev['forecast']);
        return;
      }
      if (ev is Map<String, dynamic>) _onEvent(ev);
    }
  }

  Future<dynamic> _send(Map<String, dynamic> m, {void Function(int id)? onId}) {
    final ws = _ws;
    if (ws == null) return Future<dynamic>.error(HaError('Not connected to Home Assistant.'));
    final id = _nextId++;
    onId?.call(id);
    final c = Completer<dynamic>();
    _waiting[id] = c;
    ws.add(jsonEncode({...m, 'id': id}));
    return c.future.timeout(const Duration(seconds: 20), onTimeout: () {
      _waiting.remove(id);
      throw TimeoutException("Home Assistant didn't answer.");
    });
  }

  // ---------------------------------------------------------------- data

  Future<void> _loadAll() async {
    await _loadRegistries();
    final st = await _send({'type': 'get_states'});
    states.clear();
    for (final s in (st as List? ?? const [])) {
      if (s is Map<String, dynamic>) {
        final e = _entFrom(s);
        states[e.id] = e;
      }
    }
  }

  Future<void> _loadRegistries() async {
    final res = await Future.wait<dynamic>([
      // floors arrived in Home Assistant 2024.4; older ones just have rooms
      _send({'type': 'config/floor_registry/list'}).catchError((Object _) => <dynamic>[]),
      _send({'type': 'config/area_registry/list'}),
      _send({'type': 'config/device_registry/list'}),
      _send({'type': 'config/entity_registry/list'}),
    ]);
    floors
      ..clear()
      ..addAll([
        for (final f in (res[0] as List? ?? const []))
          if (f is Map)
            Floor('${f['floor_id']}', '${f['name'] ?? f['floor_id']}', (f['level'] as num?)?.toInt()),
      ]);
    areas
      ..clear()
      ..addAll({
        for (final a in (res[1] as List? ?? const []))
          if (a is Map) '${a['area_id']}': Area('${a['area_id']}', '${a['name'] ?? a['area_id']}', a['floor_id'] as String?),
      });
    _deviceArea
      ..clear()
      ..addAll({
        for (final d in (res[2] as List? ?? const []))
          if (d is Map) '${d['id']}': d['area_id'] as String?,
      });
    _reg
      ..clear()
      ..addAll({
        for (final r in (res[3] as List? ?? const []))
          if (r is Map)
            '${r['entity_id']}': RegEntry(
              deviceId: r['device_id'] as String?,
              areaId: r['area_id'] as String?,
              hidden: r['hidden_by'] != null,
              disabled: r['disabled_by'] != null,
              category: r['entity_category'] as String?,
            ),
      });
  }

  Future<void> _reloadRegistries() async {
    try {
      await _loadRegistries();
      notifyListeners();
    } catch (_) {}
  }

  Ent _entFrom(Map<String, dynamic> s) => Ent(
        '${s['entity_id']}',
        '${s['state']}',
        Map<String, dynamic>.from((s['attributes'] as Map?) ?? const {}),
      );

  void _onEvent(Map<String, dynamic> ev) {
    final type = ev['event_type'];
    if (type == 'state_changed') {
      final d = ev['data'];
      if (d is! Map) return;
      final id = d['entity_id'];
      if (id is! String) return;
      final ns = d['new_state'];
      if (ns is Map<String, dynamic>) {
        states[id] = _entFrom(ns);
      } else {
        states.remove(id);
      }
      if (id.startsWith('automation.')) {
        // one was added, removed or renamed: read them again (several in a row become one read)
        final os = d['old_state'];
        final was = os is Map ? (os['attributes'] as Map?) : null;
        final now = ns is Map ? (ns['attributes'] as Map?) : null;
        if (os == null || ns == null || was?['id'] != now?['id'] || was?['friendly_name'] != now?['friendly_name']) {
          _reloadAutomationsSoon();
        }
        _bump();
        return;
      }
      // only redraw for the things the panel shows (sensors change all the time)
      final attrs = ns is Map ? ns['attributes'] as Map? : null;
      final battery = attrs?['device_class'] == 'battery';
      final hilo = attrs?.containsKey('next_events') ?? false;
      if (kindOf(id) != null || id.startsWith('weather.') || id == 'sun.sun' || battery || hilo) _bump();
    } else if (type is String && type.endsWith('_registry_updated')) {
      _regTimer?.cancel();
      _regTimer = Timer(const Duration(seconds: 2), _reloadRegistries);
    }
  }

  /// Redraw soon (several changes in a row become one redraw).
  void _bump() {
    if (_bumpTimer?.isActive ?? false) return;
    _bumpTimer = Timer(const Duration(milliseconds: 120), notifyListeners);
  }

  /// Asks Home Assistant to keep the weather forecast coming (daily and hourly).
  void _subscribeForecasts() {
    _forecastSubs.clear();
    final w = weather;
    if (w == null) return;
    for (final kind in const ['daily', 'hourly']) {
      _send(
        {'type': 'weather/subscribe_forecast', 'entity_id': w.id, 'forecast_type': kind},
        onId: (id) => _forecastSubs[id] = kind,
      ).catchError((Object _) => null); // not every weather service has both
    }
  }

  void _onForecast(String kind, dynamic list) {
    final out = <Fc>[];
    for (final f in (list is List ? list : const [])) {
      if (f is! Map) continue;
      final t = DateTime.tryParse('${f['datetime'] ?? ''}')?.toLocal();
      if (t == null) continue;
      out.add(Fc(
        t,
        '${f['condition'] ?? ''}',
        (f['temperature'] as num?)?.toDouble(),
        (f['templow'] as num?)?.toDouble(),
        (f['precipitation_probability'] as num?)?.round(),
      ));
    }
    final target = kind == 'hourly' ? hourly : daily;
    target
      ..clear()
      ..addAll(out);
    _bump();
  }

  /// The Hilo challenge coming up or going on, if the Hilo integration has one.
  HiloChallenge? get hilo {
    final now = DateTime.now();
    for (final e in states.values) {
      if (!e.id.startsWith('sensor.')) continue;
      final events = e.attrs['next_events'];
      if (events is! List) continue;
      if (e.state == 'off' || e.unavailable) return null;
      DateTime? at(Map ph, String k) => DateTime.tryParse('${ph[k] ?? ''}')?.toLocal();
      for (final x in events) {
        if (x is! Map) continue;
        final ph = x['phases'];
        if (ph is! Map) continue;
        final start = at(ph, 'reduction_start'), end = at(ph, 'reduction_end');
        if (start == null || end == null) continue;
        final rec = at(ph, 'recovery_end');
        if ((rec ?? end).isBefore(now)) continue;
        return HiloChallenge(e.state, at(ph, 'preheat_start'), start, end, rec);
      }
    }
    return null;
  }

  /// Sample forecast (the screenshots use it).
  @visibleForTesting
  void debugForecast({List<Fc> days = const [], List<Fc> hours = const []}) {
    daily
      ..clear()
      ..addAll(days);
    hourly
      ..clear()
      ..addAll(hours);
    notifyListeners();
  }

  /// Sample data without a Home Assistant (the screenshots use it).
  @visibleForTesting
  void debugLoad({
    required List<Floor> floors,
    required List<Area> areas,
    required Map<String, String> entityArea,
    required List<Ent> ents,
    Map<String, String> entityDevice = const {},
  }) {
    this.floors
      ..clear()
      ..addAll(floors);
    this.areas
      ..clear()
      ..addAll({for (final a in areas) a.id: a});
    _reg
      ..clear()
      ..addAll({for (final e in entityArea.entries) e.key: RegEntry(areaId: e.value)})
      ..addAll({
        for (final e in entityDevice.entries)
          e.key: RegEntry(areaId: entityArea[e.key], deviceId: e.value),
      });
    states
      ..clear()
      ..addAll({for (final e in ents) e.id: e});
    link = Link.live;
    notifyListeners();
  }

  // ---------------------------------------------------------------- automations

  void _reloadAutomationsSoon([Duration wait = const Duration(milliseconds: 1500)]) {
    _autoTimer?.cancel();
    _autoTimer = Timer(wait, () => unawaited(_loadAutomations()));
  }

  /// Reads every automation's config, to know which devices each one touches.
  Future<void> _loadAutomations() async {
    final ids = [for (final e in states.values) if (e.domain == 'automation') e.id];
    try {
      final got = await Future.wait([
        for (final id in ids)
          _send({'type': 'automation/config', 'entity_id': id}).then<Object?>((r) => r).catchError((Object _) => null),
      ]);
      final next = <String, Automation>{};
      for (var i = 0; i < ids.length; i++) {
        final r = got[i];
        final cfg = r is Map && r['config'] is Map ? Map<String, dynamic>.from(r['config'] as Map) : null;
        final cid = states[ids[i]]?.attrs['id'];
        next[ids[i]] = Automation(ids[i], cid == null ? null : '$cid', cfg, cfg == null ? {} : _touchesOf(cfg));
      }
      automations
        ..clear()
        ..addAll(next);
      automationsLoaded = true;
      notifyListeners();
    } catch (e) {
      debugPrint('Foyer Home: reading automations failed: $e');
    }
  }

  /// The panel's things an automation config mentions, by entity id or by device.
  Set<String> _touchesOf(Map<String, dynamic> cfg) {
    final out = <String>{};
    void walk(Object? v) {
      if (v is Map) {
        v.values.forEach(walk);
      } else if (v is List) {
        v.forEach(walk);
      } else if (v is String) {
        for (final part in v.split(',')) {
          final s = part.trim();
          if (states.containsKey(s)) {
            out.add(s);
          } else if (_deviceArea.containsKey(s)) {
            for (final r in _reg.entries) {
              if (r.value.deviceId == s) out.add(r.key);
            }
          }
        }
      }
    }

    walk(cfg['triggers'] ?? cfg['trigger']);
    walk(cfg['conditions'] ?? cfg['condition']);
    walk(cfg['actions'] ?? cfg['action']);
    return out;
  }

  /// The automations that touch this thing, by name.
  List<Automation> automationsFor(String entityId) {
    final out = [for (final a in automations.values) if (a.touches.contains(entityId)) a];
    String name(Automation a) => '${a.config?['alias'] ?? states[a.entityId]?.friendly ?? ''}'.toLowerCase();
    out.sort((a, b) => name(a).compareTo(name(b)));
    return out;
  }

  bool hasAutomations(String entityId) => automations.values.any((a) => a.touches.contains(entityId));

  /// Saves an automation in Home Assistant, the way its own editor does (it reloads them by
  /// itself). Null when it worked, or what went wrong.
  Future<String?> saveAutomation(String configId, Map<String, dynamic> config, Set<String> touches) async {
    final (code, body) = await _rest('POST', '/api/config/automation/config/$configId', config);
    if (code == 200) {
      // show it straight away; the real one replaces it when Home Assistant has it
      final existing = automations.values.where((a) => a.configId == configId).firstOrNull;
      final key = existing?.entityId ?? 'pending.$configId';
      automations[key] = Automation(key, configId, config, touches);
      notifyListeners();
      _reloadAutomationsSoon(const Duration(milliseconds: 900));
      return null;
    }
    return _restError(code, body);
  }

  /// Deletes an automation from Home Assistant. Null when it worked, or what went wrong.
  Future<String?> deleteAutomation(String configId) async {
    final (code, body) = await _rest('DELETE', '/api/config/automation/config/$configId');
    if (code == 200 || code == 404) {
      automations.removeWhere((_, a) => a.configId == configId);
      notifyListeners();
      _reloadAutomationsSoon(const Duration(milliseconds: 900));
      return null;
    }
    return _restError(code, body);
  }

  void setAutomationOn(String entityId, bool on) {
    final e = states[entityId];
    if (e != null) {
      e.state = on ? 'on' : 'off';
      notifyListeners();
    }
    action('automation', on ? 'turn_on' : 'turn_off', entity: entityId);
  }

  Future<bool> runAutomation(String entityId) => action('automation', 'trigger', entity: entityId);

  String _restError(int code, String body) {
    if (code == 401 || code == 403) {
      return 'Home Assistant only lets administrators save automations. Make the access token from an admin user.';
    }
    if (code == 0) return body;
    String? msg;
    try {
      final j = jsonDecode(body);
      if (j is Map) msg = '${j['message'] ?? ''}';
    } catch (_) {}
    return (msg != null && msg.isNotEmpty) ? 'Home Assistant said: $msg' : 'Home Assistant said no ($code).';
  }

  /// A REST call with the token: (status, body). Status 0 means it didn't get through.
  Future<(int, String)> _rest(String method, String path, [Object? body]) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final req = await client.openUrl(method, Uri.parse('${normBase(prefs.url)}$path'));
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer ${prefs.token.trim()}');
      if (body != null) {
        req.headers.contentType = ContentType.json;
        req.write(jsonEncode(body));
      }
      final res = await req.close().timeout(const Duration(seconds: 20));
      final text = await res.transform(utf8.decoder).join();
      return (res.statusCode, text);
    } catch (e) {
      return (0, friendlyError(e));
    } finally {
      client.close();
    }
  }

  /// Sample automations for the screenshots: (automation entity, its state, config).
  @visibleForTesting
  void debugAutomations(List<(Ent, Map<String, dynamic>)> list) {
    automations.clear();
    for (final (e, cfg) in list) {
      states[e.id] = e;
      automations[e.id] = Automation(e.id, '${e.attrs['id'] ?? e.id}', cfg, _touchesOf(cfg));
    }
    automationsLoaded = true;
    notifyListeners();
  }

  // ---------------------------------------------------------------- what the panel shows

  /// What the panel calls something, with its room: "Living Room Lights", "Front Door".
  String labelOf(String entityId) {
    for (final f in house()) {
      for (final r in f.rooms) {
        for (final i in r.items) {
          if (i.ent.id != entityId) continue;
          final room = roomName(r.area);
          return room.isEmpty || i.name.toLowerCase().startsWith(room.toLowerCase()) ? i.name : '$room ${i.name}';
        }
      }
    }
    return prefs.names[entityId] ?? states[entityId]?.friendly ?? entityId;
  }

  /// The room something is in ('' when it has none).
  String roomOf(String entityId) {
    final r = _reg[entityId];
    final dev = r?.deviceId;
    final a = r?.areaId ?? (dev != null ? _deviceArea[dev] : null);
    return areas[a]?.name ?? '';
  }

  /// Every lock that isn't hidden, whether or not it has a room (for the badge on the clock).
  List<Ent> get locks {
    final out = [
      for (final e in states.values)
        if (e.domain == 'lock' &&
            !prefs.hidden.contains(e.id) &&
            (!_autoHidden(e.id, _reg[e.id]) || prefs.shown.contains(e.id)))
          e
    ];
    out.sort((a, b) => a.friendly.toLowerCase().compareTo(b.friendly.toLowerCase()));
    return out;
  }

  /// A lock's battery in percent: the battery sensor on the same device (August and Yale add
  /// one), or the lock's own battery_level; null if neither is known.
  int? batteryOf(Ent e) {
    final dev = _reg[e.id]?.deviceId;
    if (dev != null) {
      for (final r in _reg.entries) {
        if (r.value.deviceId != dev || !r.key.startsWith('sensor.')) continue;
        final s = states[r.key];
        if (s == null || s.attrs['device_class'] != 'battery') continue;
        final v = num.tryParse(s.state);
        if (v != null) return v.round();
      }
    }
    final b = e.attrs['battery_level'];
    return b is num ? b.round() : null;
  }

  Ent? get weather {
    for (final e in states.values) {
      if (e.domain == 'weather') return e;
    }
    return null;
  }

  /// Today's sunrise and sunset (time of day only), from sun.sun.
  (DateTime, DateTime)? get sun {
    final s = states['sun.sun'];
    final r = DateTime.tryParse('${s?.attrs['next_rising'] ?? ''}')?.toLocal();
    final t = DateTime.tryParse('${s?.attrs['next_setting'] ?? ''}')?.toLocal();
    if (r == null || t == null) return null;
    final now = DateTime.now();
    return (
      DateTime(now.year, now.month, now.day, r.hour, r.minute),
      DateTime(now.year, now.month, now.day, t.hour, t.minute),
    );
  }

  /// The floors, top floor first, each with its rooms and tiles.
  List<FloorView> house() {
    final p = prefs;
    final byArea = <String, List<Ent>>{};
    for (final e in states.values) {
      if (kindOf(e.id) == null) continue;
      if (p.hidden.contains(e.id)) continue;
      final r = _reg[e.id];
      if (_autoHidden(e.id, r) && !p.shown.contains(e.id)) continue;
      final dev = r?.deviceId;
      final a = r?.areaId ?? (dev != null ? _deviceArea[dev] : null);
      // things that aren't in a room (yet) still show, in a "No room" room
      (byArea[a != null && areas.containsKey(a) ? a : _noRoom.id] ??= []).add(e);
    }

    Room roomFor(Area a) {
      final ents = byArea[a.id] ?? const <Ent>[];
      final climates = ents.where((e) => e.domain == 'climate').length;
      final items = [for (final e in ents) Item(e, kindOf(e.id)!, tileName(e, a, climates))];
      items.sort((x, y) {
        final c = x.kind.index.compareTo(y.kind.index);
        return c != 0 ? c : x.name.toLowerCase().compareTo(y.name.toLowerCase());
      });
      return Room(a, items);
    }

    final sorted = [...floors]..sort((a, b) {
        final la = a.level, lb = b.level;
        if (la == null && lb == null) return 0;
        if (la == null) return 1;
        if (lb == null) return -1;
        return lb.compareTo(la);
      });
    final ids = {for (final f in floors) f.id};
    final out = <FloorView>[];
    for (final f in sorted) {
      final rooms = [
        for (final a in areas.values)
          if (a.floorId == f.id && byArea.containsKey(a.id)) roomFor(a)
      ];
      if (rooms.isNotEmpty) out.add(FloorView(f, rooms));
    }
    final loose = [
      for (final a in areas.values)
        if ((a.floorId == null || !ids.contains(a.floorId)) && byArea.containsKey(a.id)) roomFor(a),
      if (byArea.containsKey(_noRoom.id)) roomFor(_noRoom),
    ];
    if (loose.isNotEmpty) out.add(FloorView(Floor('_other', out.isEmpty ? 'Home' : 'Other rooms', null), loose));
    return out;
  }

  static final _noRoom = Area(kNoRoomId, 'No room', null);

  /// Everything the panel could show (for Settings > Hidden items).
  List<(Ent, String)> everything() {
    final out = <(Ent, String)>[];
    for (final e in states.values) {
      if (kindOf(e.id) == null) continue;
      final r = _reg[e.id];
      final dev = r?.deviceId;
      final a = r?.areaId ?? (dev != null ? _deviceArea[dev] : null);
      out.add((e, areas[a]?.name ?? 'No room'));
    }
    out.sort((x, y) => x.$1.friendly.toLowerCase().compareTo(y.$1.friendly.toLowerCase()));
    return out;
  }

  bool isAutoHidden(String id) => _autoHidden(id, _reg[id]);

  /// A short name inside its room: "Tree" rather than "Living Room Tree".
  String tileName(Ent e, Area a, int climatesInRoom) {
    final own = prefs.names[e.id];
    if (own != null && own.trim().isNotEmpty) return own.trim();
    if (e.domain == 'climate' && climatesInRoom == 1) return 'Thermostat';
    var n = e.friendly;
    final an = a.name.trim();
    if (n.toLowerCase().startsWith('${an.toLowerCase()} ')) n = n.substring(an.length + 1).trim();
    if (n.toLowerCase().endsWith(' switch')) n = n.substring(0, n.length - 7).trim();
    if (n.isEmpty || n.toLowerCase() == an.toLowerCase()) {
      n = switch (e.domain) { 'light' => 'Lights', 'climate' => 'Thermostat', 'lock' => 'Lock', _ => an };
    }
    return n[0].toUpperCase() + n.substring(1);
  }

  // ---------------------------------------------------------------- actions

  Future<bool> action(String domain, String service, {Object? entity, Map<String, dynamic>? data}) async {
    try {
      await _send({
        'type': 'call_service',
        'domain': domain,
        'service': service,
        if (data != null) 'service_data': data,
        if (entity != null) 'target': {'entity_id': entity},
      });
      return true;
    } catch (e) {
      debugPrint('Foyer Home: $domain.$service failed: $e');
      return false;
    }
  }

  void toggle(Ent e) {
    e.state = e.on ? 'off' : 'on'; // show it right away; Home Assistant confirms a moment later
    notifyListeners();
    action(e.domain, 'toggle', entity: e.id);
  }

  void setBrightness(Ent e, int pct) {
    e.state = pct > 0 ? 'on' : 'off';
    e.attrs['brightness'] = (pct * 255 / 100).round();
    notifyListeners();
    if (pct <= 0) {
      action('light', 'turn_off', entity: e.id);
    } else {
      action('light', 'turn_on', entity: e.id, data: {'brightness_pct': pct});
    }
  }

  void setColor(Ent e, List<int> rgb) {
    e.state = 'on';
    e.attrs['rgb_color'] = rgb;
    notifyListeners();
    action('light', 'turn_on', entity: e.id, data: {'rgb_color': rgb});
  }

  void setWarm(Ent e) {
    e.state = 'on';
    e.attrs.remove('rgb_color');
    notifyListeners();
    action('light', 'turn_on', entity: e.id, data: {'color_temp_kelvin': 2700});
  }

  void setTemp(Ent e, double t) {
    e.attrs['temperature'] = t;
    notifyListeners();
    action('climate', 'set_temperature', entity: e.id, data: {'temperature': t});
  }

  void lightsOff(Iterable<Ent> lights) {
    final ids = [for (final e in lights) if (e.on) e.id];
    if (ids.isEmpty) return;
    for (final e in lights) {
      e.state = 'off';
    }
    notifyListeners();
    action('light', 'turn_off', entity: ids);
  }

  void setLock(Ent e, bool lock) => action('lock', lock ? 'lock' : 'unlock', entity: e.id);

  // ---------------------------------------------------------------- tablet battery → Home Assistant

  /// Posts sensor.foyer_home_battery (it comes back by itself within minutes after Home Assistant restarts).
  Future<void> reportBattery(int level, bool charging) async {
    if (!prefs.configured || level < 0) return;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final req = await client.postUrl(Uri.parse('${normBase(prefs.url)}/api/states/sensor.foyer_home_battery'));
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer ${prefs.token.trim()}');
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode({
        'state': level,
        'attributes': {
          'unit_of_measurement': '%',
          'device_class': 'battery',
          'state_class': 'measurement',
          'friendly_name': 'Foyer Home battery',
          'charging': charging,
          'icon': charging ? 'mdi:battery-charging' : 'mdi:battery',
        },
      }));
      final res = await req.close();
      await res.drain<void>();
    } catch (e) {
      debugPrint('Foyer Home: battery report failed: $e');
    } finally {
      client.close();
    }
  }

  /// Checks an address and token without keeping the connection (first-run setup).
  static Future<String?> test(String url, String token) async {
    WebSocket? ws;
    try {
      ws = await WebSocket.connect(_wsUrl(url)).timeout(const Duration(seconds: 10));
      final sock = ws;
      final done = Completer<String?>();
      sock.listen(
        (raw) {
          dynamic m;
          try {
            m = jsonDecode(raw as String);
          } catch (_) {
            return;
          }
          if (m is! Map) return;
          if (m['type'] == 'auth_required') {
            sock.add(jsonEncode({'type': 'auth', 'access_token': token.trim()}));
          } else if (m['type'] == 'auth_ok') {
            if (!done.isCompleted) done.complete(null);
          } else if (m['type'] == 'auth_invalid') {
            if (!done.isCompleted) done.complete('Home Assistant turned down that access token. Check you copied all of it.');
          }
        },
        onDone: () {
          if (!done.isCompleted) done.complete('Home Assistant closed the connection.');
        },
        onError: (Object e) {
          if (!done.isCompleted) done.complete(friendlyError(e));
        },
      );
      return await done.future.timeout(const Duration(seconds: 12), onTimeout: () => "Home Assistant didn't answer.");
    } catch (e) {
      return friendlyError(e);
    } finally {
      await ws?.close();
    }
  }
}
