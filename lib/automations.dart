// Schedules: the automations Foyer Home makes and edits. "At a time, on these days, do this
// to this thing", saved in Home Assistant as an ordinary automation (so it runs even when the
// tablet is off, and shows in Home Assistant's own list). Anything more involved is left for
// Home Assistant's editor: the panel lists it, switches it on and off and runs it, but
// doesn't change it.
import 'ha.dart';
import 'store.dart';

/// What a schedule does.
enum Act { on, off, temp, lock, unlock }

const kEveryDay = {1, 2, 3, 4, 5, 6, 7}; // DateTime.weekday: 1 = Monday
const _wd = ['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun'];

class Schedule {
  Schedule({
    required this.entity,
    required this.act,
    this.minutes = 7 * 60,
    Set<int>? days,
    this.brightness,
    this.temp,
    this.name,
    this.configId,
  }) : days = {...(days ?? kEveryDay)};

  final String entity; // the thing it acts on
  Act act;
  int minutes; // time of day, minutes after midnight
  Set<int> days;
  int? brightness; // lights turning on: 1–100 % (null leaves the brightness alone)
  double? temp; // thermostats
  String? name; // what it's called in Home Assistant (null: written for you)
  String? configId; // once it's saved

  Schedule copy() => Schedule(
        entity: entity,
        act: act,
        minutes: minutes,
        days: days,
        brightness: brightness,
        temp: temp,
        name: name,
        configId: configId,
      );

  String get domain => entity.substring(0, entity.indexOf('.'));

  /// The same schedule (when, days, what), ignoring names and ids.
  bool sameAs(Schedule o) =>
      o.entity == entity &&
      o.act == act &&
      o.minutes == minutes &&
      o.days.length == days.length &&
      o.days.containsAll(days) &&
      o.brightness == brightness &&
      o.temp == temp;
}

/// A schedule's first draft for this thing: on at 7 in the morning, every day.
Schedule newSchedule(Item item, {bool fahrenheit = false}) => Schedule(
      entity: item.ent.id,
      act: switch (item.kind) { Kind.climate => Act.temp, Kind.lock => Act.lock, _ => Act.on },
      minutes: item.kind == Kind.lock ? 23 * 60 : 7 * 60,
      brightness: item.kind == Kind.light && item.ent.dimmable ? 100 : null,
      temp: item.kind == Kind.climate ? (item.ent.target ?? (fahrenheit ? 68 : 20)) : null,
    );

/// A few schedules worth having for this kind of thing (the ones it already has are left out).
/// Thermostat ideas follow Home Assistant's unit: 18° / 21° in °C, 64° / 70° in °F.
List<(String, Schedule)> ideasFor(Item item, List<Schedule> have, {bool fahrenheit = false}) {
  final id = item.ent.id;
  final dim = item.ent.dimmable;
  final (cool, warm) = fahrenheit ? (64.0, 70.0) : (18.0, 21.0);
  final out = switch (item.kind) {
    Kind.light => [
        ('On at 6:30 AM on weekdays', Schedule(entity: id, act: Act.on, minutes: 6 * 60 + 30, days: {1, 2, 3, 4, 5}, brightness: dim ? 100 : null)),
        ('Off at 11:00 PM every night', Schedule(entity: id, act: Act.off, minutes: 23 * 60)),
        if (dim) ('Dim to 20% at 10:00 PM', Schedule(entity: id, act: Act.on, minutes: 22 * 60, brightness: 20)),
      ],
    Kind.climate => [
        ('${cool.round()}° at bedtime, 10:00 PM', Schedule(entity: id, act: Act.temp, minutes: 22 * 60, temp: cool)),
        ('${warm.round()}° at 6:30 AM on weekdays',
            Schedule(entity: id, act: Act.temp, minutes: 6 * 60 + 30, days: {1, 2, 3, 4, 5}, temp: warm)),
      ],
    Kind.plug => [
        ('On at 5:00 PM every day', Schedule(entity: id, act: Act.on, minutes: 17 * 60)),
        ('Off at 11:00 PM every night', Schedule(entity: id, act: Act.off, minutes: 23 * 60)),
      ],
    Kind.lock => [
        ('Lock at 11:00 PM every night', Schedule(entity: id, act: Act.lock, minutes: 23 * 60)),
      ],
  };
  return [for (final i in out) if (!have.any((h) => h.sameAs(i.$2))) i];
}

// ------------------------------------------------------------------ Home Assistant's format

String _hhmmss(int minutes) =>
    '${(minutes ~/ 60).toString().padLeft(2, '0')}:${(minutes % 60).toString().padLeft(2, '0')}:00';

/// The automation Home Assistant saves (its current format: triggers / conditions / actions).
Map<String, dynamic> toConfig(Schedule s, String alias) {
  final target = {'entity_id': s.entity};
  final Map<String, dynamic> act = switch (s.act) {
    Act.on => {
        'action': '${s.domain}.turn_on',
        'target': target,
        if (s.domain == 'light' && s.brightness != null) 'data': {'brightness_pct': s.brightness},
      },
    Act.off => {'action': '${s.domain}.turn_off', 'target': target},
    Act.temp => {'action': 'climate.set_temperature', 'target': target, 'data': {'temperature': s.temp}},
    Act.lock => {'action': 'lock.lock', 'target': target},
    Act.unlock => {'action': 'lock.unlock', 'target': target},
  };
  final days = [for (var d = 1; d <= 7; d++) if (s.days.contains(d)) _wd[d - 1]];
  return {
    'alias': alias,
    'description': 'Made on Foyer Home',
    'triggers': [
      {'trigger': 'time', 'at': _hhmmss(s.minutes)},
    ],
    'conditions': [
      if (days.length < 7) {'condition': 'time', 'weekday': days},
    ],
    'actions': [act],
    'mode': 'single',
  };
}

List<dynamic> _list(Object? v) => v == null ? const [] : (v is List ? v : [v]);

/// Reads a saved automation back as a schedule, or null when it's more than a schedule
/// (those are edited in Home Assistant). Takes Home Assistant's older format too.
Schedule? fromConfig(Map<String, dynamic> c, {String? configId}) {
  const known = {'id', 'alias', 'description', 'triggers', 'trigger', 'conditions', 'condition', 'actions', 'action', 'mode'};
  if (c.keys.any((k) => !known.contains(k))) return null;

  // when: one time of day
  final trig = _list(c['triggers'] ?? c['trigger']);
  if (trig.length != 1 || trig.first is! Map) return null;
  final t = trig.first as Map;
  if ((t['trigger'] ?? t['platform']) != 'time') return null;
  if (t.keys.any((k) => !const {'trigger', 'platform', 'at', 'id'}.contains(k))) return null;
  final at = _list(t['at']);
  if (at.length != 1 || at.first is! String) return null;
  final hm = RegExp(r'^(\d{1,2}):(\d{2})(?::00)?$').firstMatch((at.first as String).trim());
  if (hm == null) return null;
  final minutes = int.parse(hm[1]!) * 60 + int.parse(hm[2]!);
  if (minutes >= 24 * 60) return null;

  // only on: some days of the week, or none (every day)
  var days = {...kEveryDay};
  final cond = _list(c['conditions'] ?? c['condition']);
  if (cond.length > 1) return null;
  if (cond.length == 1) {
    final w = cond.first;
    if (w is! Map || w['condition'] != 'time') return null;
    if (w.keys.any((k) => !const {'condition', 'weekday'}.contains(k))) return null;
    final names = _list(w['weekday']);
    days = {for (final n in names) _wd.indexOf('$n') + 1};
    if (days.contains(0) || days.isEmpty) return null;
  }

  // then: one action on one thing
  final acts = _list(c['actions'] ?? c['action']);
  if (acts.length != 1 || acts.first is! Map) return null;
  final a = acts.first as Map;
  if (a.keys.any((k) => !const {'action', 'service', 'target', 'data', 'entity_id', 'metadata'}.contains(k))) return null;
  final service = '${a['action'] ?? a['service'] ?? ''}';
  final data = Map<String, dynamic>.from((a['data'] as Map?) ?? const {});
  final tgt = a['target'];
  final ids = _list(tgt is Map ? tgt['entity_id'] : (a['entity_id'] ?? data.remove('entity_id')));
  if (tgt is Map && tgt.keys.any((k) => k != 'entity_id')) return null;
  if (ids.length != 1 || ids.first is! String) return null;
  final entity = ids.first as String;
  final domain = entity.contains('.') ? entity.substring(0, entity.indexOf('.')) : '';

  Schedule make(Act act, {int? brightness, double? temp}) => Schedule(
        entity: entity,
        act: act,
        minutes: minutes,
        days: days,
        brightness: brightness,
        temp: temp,
        name: c['alias'] as String?,
        configId: configId ?? c['id'] as String?,
      );

  final switchable = kindOf(entity) == Kind.light || kindOf(entity) == Kind.plug;
  if (switchable && service == '$domain.turn_on') {
    if (data.keys.any((k) => k != 'brightness_pct') || (domain != 'light' && data.isNotEmpty)) return null;
    final b = data['brightness_pct'];
    if (b != null && b is! num) return null;
    return make(Act.on, brightness: (b as num?)?.round());
  }
  if (switchable && service == '$domain.turn_off' && data.isEmpty) return make(Act.off);
  if (service == 'climate.set_temperature' && domain == 'climate') {
    if (data.keys.length != 1 || data['temperature'] is! num) return null;
    return make(Act.temp, temp: (data['temperature'] as num).toDouble());
  }
  if (service == 'lock.lock' && data.isEmpty) return make(Act.lock);
  if (service == 'lock.unlock' && data.isEmpty) return make(Act.unlock);
  return null;
}

// ------------------------------------------------------------------ in words

String _pct(int? b) => b == null || b >= 100 ? '' : ' to $b%';

/// "On at 7:00 AM", "18° at 10:00 PM", "Lock at 11:00 PM"
String shortTitle(Schedule s, bool h24) {
  final at = clockAt(s.minutes, h24);
  return switch (s.act) {
    Act.on => 'On${_pct(s.brightness)} at $at',
    Act.off => 'Off at $at',
    Act.temp => '${_deg(s.temp)}° at $at',
    Act.lock => 'Lock at $at',
    Act.unlock => 'Unlock at $at',
  };
}

String _deg(double? t) => t == null ? '—' : (t % 1 == 0 ? t.toStringAsFixed(0) : t.toStringAsFixed(1));

/// What it's called in Home Assistant when you haven't named it: "Living Room Lights – On at 7:00 AM".
String autoName(Schedule s, String label, bool h24) => '$label – ${shortTitle(s, h24)}';

/// Its title on the panel: your name for it, or the short one when the name is the written one.
String displayName(Schedule s, String label, bool h24) {
  final n = s.name;
  if (n == null || n.trim().isEmpty) return shortTitle(s, h24);
  final prefix = '$label – ';
  return n.startsWith(prefix) ? n.substring(prefix.length) : n;
}

/// "Every day", "Weekdays", "Weekends", "Mon, Wed, Fri"
String daysShort(Set<int> d) {
  if (d.length == 7) return 'Every day';
  if (d.length == 5 && d.containsAll(const {1, 2, 3, 4, 5})) return 'Weekdays';
  if (d.length == 2 && d.containsAll(const {6, 7})) return 'Weekends';
  const n = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  return [for (var i = 1; i <= 7; i++) if (d.contains(i)) n[i - 1]].join(', ');
}

String _daysPhrase(Set<int> d) {
  if (d.length == 7) return 'Every day';
  if (d.length == 5 && d.containsAll(const {1, 2, 3, 4, 5})) return 'On weekdays';
  if (d.length == 2 && d.containsAll(const {6, 7})) return 'On weekends';
  const n = ['Mondays', 'Tuesdays', 'Wednesdays', 'Thursdays', 'Fridays', 'Saturdays', 'Sundays'];
  final names = [for (var i = 1; i <= 7; i++) if (d.contains(i)) n[i - 1]];
  if (names.length == 1) return 'On ${names.first}';
  return 'On ${names.sublist(0, names.length - 1).join(', ')} and ${names.last}';
}

/// "turn on to 70%", "set to 18°", "lock"
String doing(Schedule s) => switch (s.act) {
      Act.on => 'turn on${_pct(s.brightness)}',
      Act.off => 'turn off',
      Act.temp => 'set to ${_deg(s.temp)}°',
      Act.lock => 'lock',
      Act.unlock => 'unlock',
    };

/// "Every day at 7:00 AM, turn the Living Room Lights on to 70%."
String sentence(Schedule s, String label, bool h24) {
  final what = switch (s.act) {
    Act.on => 'turn the $label on${_pct(s.brightness)}',
    Act.off => 'turn the $label off',
    Act.temp => 'set the $label to ${_deg(s.temp)}°',
    Act.lock => 'lock the $label',
    Act.unlock => 'unlock the $label',
  };
  return '${_daysPhrase(s.days)} at ${clockAt(s.minutes, h24)}, $what.';
}

/// "Weekdays at 7:00 AM · turn on to 70%"
String scheduleLine(Schedule s, bool h24) => '${daysShort(s.days)} at ${clockAt(s.minutes, h24)} · ${doing(s)}';

/// "Ran today at 7:00 AM", "Ran yesterday at 11:00 PM", "Ran Sunday at 8:05 PM", "Hasn't run yet"
String lastRan(Object? lastTriggered, bool h24, {DateTime? now}) {
  final t = DateTime.tryParse('${lastTriggered ?? ''}')?.toLocal();
  if (t == null) return "Hasn't run yet";
  final n = now ?? DateTime.now();
  final today = DateTime(n.year, n.month, n.day);
  final day = DateTime(t.year, t.month, t.day);
  final ago = today.difference(day).inDays;
  final at = shortTime(t, h24);
  if (ago <= 0) return 'Ran today at $at';
  if (ago == 1) return 'Ran yesterday at $at';
  if (ago < 7) return 'Ran ${dayName(t)} at $at';
  return 'Ran ${shortDate(t)}';
}
