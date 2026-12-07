// Settings (kept on the tablet) and the few Android bits, all through one method channel
// that MainActivity.kt answers.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

const MethodChannel kChannel = MethodChannel('foyer_home');

/// What the PIN can guard. [manage] is changing the PIN settings themselves (always asks).
enum PinFor { unlock, settings, automations, manage }

/// The app's last messages (connection trouble, errors), for Settings → Report a problem.
final List<String> kLog = [];

void logLine(String message) {
  final t = DateTime.now();
  String two(int n) => n.toString().padLeft(2, '0');
  kLog.add('${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}:${two(t.second)}  $message');
  if (kLog.length > 150) kLog.removeRange(0, kLog.length - 150);
  _saveLogSoon();
}

/// Where the messages are kept too, so after Foyer Home stops unexpectedly the next start can
/// tell what happened just before (set by startStops once it has read the last run's).
File? kLogFile;
Timer? _logSave;

void _saveLogSoon() {
  if (kLogFile == null || _logSave != null) return;
  _logSave = Timer(const Duration(seconds: 2), () {
    _logSave = null;
    unawaited(kLogFile?.writeAsString(kLog.join('\n')).then((_) {}, onError: (Object _) {}));
  });
}

/// Saves the messages now (after setting kLogFile).
void saveLogNow() => _saveLogSoon();

/// The tablet: manufacturer, model, Android version (empty when it can't say).
Future<Map<String, dynamic>> deviceInfo() async {
  try {
    return await kChannel.invokeMapMethod<String, dynamic>('deviceInfo') ?? {};
  } catch (_) {
    return {};
  }
}

/// Android's share sheet with [text] (email, messages, …). False when it couldn't open.
Future<bool> shareText(String subject, String text) async {
  try {
    return await kChannel.invokeMethod<bool>('share', {'subject': subject, 'text': text}) ?? false;
  } catch (_) {
    return false;
  }
}

/// The tablet's battery as last read (level 0-100, charging), for the clock; null until known.
final ValueNotifier<(int, bool)?> kBattery = ValueNotifier(null);

/// Battery level (0-100, -1 if unknown) and whether it's charging.
Future<(int, bool)> batteryNow() async {
  try {
    final m = await kChannel.invokeMapMethod<String, dynamic>('battery');
    return ((m?['level'] as num?)?.toInt() ?? -1, m?['charging'] == true);
  } catch (_) {
    return (-1, false);
  }
}

/// Screen brightness for this app only: 0.0-1.0, or null to follow the tablet's own setting.
Future<void> setBrightness(double? v) async {
  try {
    await kChannel.invokeMethod('brightness', {'value': v ?? -1.0});
  } catch (_) {}
}

/// Which cameras the tablet has, for scanning: (front, back). Neither when it can't scan.
Future<(bool, bool)> cameras() async {
  try {
    final m = await kChannel.invokeMapMethod<String, dynamic>('cameras');
    return (m?['front'] == true, m?['back'] == true);
  } catch (_) {
    return (false, false);
  }
}

/// Scans a QR code with the front or back camera: its text, or null if cancelled.
/// Throws a PlatformException ('noPermission', 'noScanner', 'busy') when it can't.
Future<String?> scanQr({required bool front}) => kChannel.invokeMethod<String>('scanQr', {'front': front});

/// What a scanned QR code holds: Home Assistant's access token, or else its address.
({String? token, String? url}) readQr(String raw) {
  final s = raw.trim();
  // the token Home Assistant makes is a JWT: three base64url parts with dots between
  final jwt = RegExp(r'[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}').firstMatch(s);
  if (jwt != null) return (token: jwt.group(0), url: null);
  if (RegExp(r'^https?://', caseSensitive: false).hasMatch(s) && !s.contains(' ')) return (token: null, url: s);
  if (s.length >= 20 && !s.contains(RegExp(r'\s'))) return (token: s, url: null); // a token of some other shape
  return (token: null, url: null);
}

Future<String> appVersion() async {
  try {
    return await kChannel.invokeMethod<String>('version') ?? '';
  } catch (_) {
    return '';
  }
}

/// Everything you can change in Settings.
class Prefs extends ChangeNotifier {
  // Home Assistant
  String url = '';
  String token = '';

  // Panel
  String startFloor = ''; // floor id, '' = the floor at level 0 (or the first one)
  int idleSecs = 90; // back to the clock after this long untouched; 0 = never
  bool clock24 = false;
  String scene = ''; // '' = take turns through the day, or one scene's key
  String orientation = 'landscape'; // landscape, portrait, auto
  bool seasonal = true; // Foyer TV's holidays, the week around each day
  String forecast = 'daily'; // on the clock: daily, hourly, off
  String forecastSide = 'right'; // right, left, or under (directly under the time)
  bool weatherFx = true; // rain, snow, fog… over the scenery when it's like that outside
  String pin = ''; // 4 digits, or '' for none
  bool pinUnlock = true; // ask for it to unlock doors
  bool pinSettings = true; // … to open Settings
  bool pinAutomations = true; // … to change automations
  bool hilo = true; // the Hilo challenge banner, when the Hilo integration has one

  // Updates from GitHub
  bool autoUpdateCheck = true;
  String githubToken = ''; // read-only, only while the repo is private

  // Screen
  bool nightDim = true;
  int dimFrom = 22 * 60; // minutes after midnight
  int dimTo = 7 * 60;
  int dimLevel = 6; // percent

  // Battery sensor in Home Assistant (for a smart-plug charging automation)
  bool reportBattery = true;
  bool showBattery = true; // the tablet's battery on the clock, next to the weather

  // Your own tidy-ups: things hidden from the panel, and names you gave tiles
  Set<String> hidden = {};
  Set<String> shown = {}; // things Foyer Home hides by itself that you chose to show
  Map<String, String> names = {};

  bool loaded = false;
  bool get configured => url.isNotEmpty && token.isNotEmpty;

  Future<void> load() async {
    try {
      final s = await kChannel.invokeMethod<String>('load');
      if (s != null && s.isNotEmpty) _fromJson(jsonDecode(s) as Map<String, dynamic>);
    } catch (e) {
      debugPrint('Foyer Home: could not read settings: $e');
    }
    loaded = true;
    notifyListeners();
  }

  /// Change something and keep it.
  Future<void> save([void Function(Prefs p)? change]) async {
    change?.call(this);
    notifyListeners();
    try {
      await kChannel.invokeMethod('save', {'json': jsonEncode(_toJson())});
    } catch (e) {
      debugPrint('Foyer Home: could not save settings: $e');
    }
  }

  bool isDimTime(DateTime now) {
    if (!nightDim) return false;
    final m = now.hour * 60 + now.minute;
    return dimFrom <= dimTo ? (m >= dimFrom && m < dimTo) : (m >= dimFrom || m < dimTo);
  }

  /// Whether [what] needs the PIN (never when there isn't one).
  bool needsPin(PinFor what) =>
      pin.isNotEmpty &&
      switch (what) {
        PinFor.unlock => pinUnlock,
        PinFor.settings => pinSettings,
        PinFor.automations => pinAutomations,
        PinFor.manage => true,
      };

  Map<String, dynamic> _toJson() => {
        'url': url,
        'token': token,
        'startFloor': startFloor,
        'idleSecs': idleSecs,
        'clock24': clock24,
        'scene': scene,
        'orientation': orientation,
        'seasonal': seasonal,
        'forecast': forecast,
        'forecastSide': forecastSide,
        'weatherFx': weatherFx,
        'pin': pin,
        'pinUnlock': pinUnlock,
        'pinSettings': pinSettings,
        'pinAutomations': pinAutomations,
        'hilo': hilo,
        'autoUpdateCheck': autoUpdateCheck,
        'githubToken': githubToken,
        'nightDim': nightDim,
        'dimFrom': dimFrom,
        'dimTo': dimTo,
        'dimLevel': dimLevel,
        'reportBattery': reportBattery,
        'showBattery': showBattery,
        'hidden': hidden.toList(),
        'shown': shown.toList(),
        'names': names,
      };

  void _fromJson(Map<String, dynamic> j) {
    url = j['url'] as String? ?? url;
    token = j['token'] as String? ?? token;
    startFloor = j['startFloor'] as String? ?? startFloor;
    idleSecs = (j['idleSecs'] as num?)?.toInt() ?? idleSecs;
    clock24 = j['clock24'] as bool? ?? clock24;
    scene = j['scene'] as String? ?? scene;
    orientation = j['orientation'] as String? ?? orientation;
    seasonal = j['seasonal'] as bool? ?? seasonal;
    forecast = j['forecast'] as String? ?? forecast;
    forecastSide = j['forecastSide'] as String? ?? forecastSide;
    weatherFx = j['weatherFx'] as bool? ?? weatherFx;
    pin = j['pin'] as String? ?? pin;
    pinUnlock = j['pinUnlock'] as bool? ?? pinUnlock;
    pinSettings = j['pinSettings'] as bool? ?? pinSettings;
    pinAutomations = j['pinAutomations'] as bool? ?? pinAutomations;
    hilo = j['hilo'] as bool? ?? hilo;
    autoUpdateCheck = j['autoUpdateCheck'] as bool? ?? autoUpdateCheck;
    githubToken = j['githubToken'] as String? ?? githubToken;
    nightDim = j['nightDim'] as bool? ?? nightDim;
    dimFrom = (j['dimFrom'] as num?)?.toInt() ?? dimFrom;
    dimTo = (j['dimTo'] as num?)?.toInt() ?? dimTo;
    dimLevel = (j['dimLevel'] as num?)?.toInt() ?? dimLevel;
    reportBattery = j['reportBattery'] as bool? ?? reportBattery;
    showBattery = j['showBattery'] as bool? ?? showBattery;
    hidden = {for (final e in (j['hidden'] as List? ?? const [])) '$e'};
    shown = {for (final e in (j['shown'] as List? ?? const [])) '$e'};
    names = {
      for (final e in ((j['names'] as Map?) ?? const {}).entries) '${e.key}': '${e.value}',
    };
  }
}

/// "22:00" or "10:00 PM" for minutes after midnight.
String clockLabel(int minutes, bool h24) {
  final h = (minutes ~/ 60) % 24, m = minutes % 60;
  final mm = m.toString().padLeft(2, '0');
  if (h24) return '${h.toString().padLeft(2, '0')}:$mm';
  final h12 = h % 12 == 0 ? 12 : h % 12;
  return '$h12:$mm ${h < 12 ? 'AM' : 'PM'}';
}

/// "6 AM", "6:30 PM" (or "06:00" on a 24-hour clock).
String shortTime(DateTime d, bool h24) {
  final mm = d.minute.toString().padLeft(2, '0');
  if (h24) return '${d.hour.toString().padLeft(2, '0')}:$mm';
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  return '${d.minute == 0 ? '$h' : '$h:$mm'} ${d.hour < 12 ? 'AM' : 'PM'}';
}

/// "6–10 AM", "11 AM – 2 PM" or "06:00–10:00".
String timeRange(DateTime a, DateTime b, bool h24) {
  if (h24) return '${shortTime(a, true)}–${shortTime(b, true)}';
  final sameHalf = (a.hour < 12) == (b.hour < 12);
  if (sameHalf) {
    final first = shortTime(a, false);
    return '${first.substring(0, first.length - 3)}–${shortTime(b, false)}';
  }
  return '${shortTime(a, false)} – ${shortTime(b, false)}';
}

const _days = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
const _months = [
  'January', 'February', 'March', 'April', 'May', 'June',
  'July', 'August', 'September', 'October', 'November', 'December'
];

/// "Fri"
String shortDay(DateTime d) => _days[d.weekday - 1].substring(0, 3);

/// "Friday"
String dayName(DateTime d) => _days[d.weekday - 1];

/// A time of day from minutes after midnight: "7:00 AM" or "07:00".
String clockAt(int minutes, bool h24) {
  final h = (minutes ~/ 60) % 24, m = minutes % 60;
  final mm = m.toString().padLeft(2, '0');
  if (h24) return '${h.toString().padLeft(2, '0')}:$mm';
  return '${h % 12 == 0 ? 12 : h % 12}:$mm ${h < 12 ? 'AM' : 'PM'}';
}

/// Someone touched a screen pushed over the panel (the item panel), so the panel shouldn't
/// go back to the clock or dim underneath it.
final kTouched = ValueNotifier<int>(0);

/// "Dec 19"
String shortDate(DateTime d) => '${_months[d.month - 1].substring(0, 3)} ${d.day}';

/// "Wednesday, December 2"
String longDate(DateTime d) => '${_days[d.weekday - 1]}, ${_months[d.month - 1]} ${d.day}';

/// "10:45" or "22:45" (no AM/PM, like Foyer's big clock)
String timeNow(DateTime d, bool h24) {
  final m = d.minute.toString().padLeft(2, '0');
  if (h24) return '${d.hour.toString().padLeft(2, '0')}:$m';
  return '${d.hour % 12 == 0 ? 12 : d.hour % 12}:$m';
}

String greeting(DateTime d) {
  final h = d.hour;
  if (h >= 5 && h < 12) return 'Good morning';
  if (h >= 12 && h < 17) return 'Good afternoon';
  if (h >= 17 && h < 22) return 'Good evening';
  return 'Good night';
}
