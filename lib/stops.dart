// Why Foyer Home stopped: Android's record of how each earlier run ended (crash, freeze, closed
// for memory…) and the last messages before it, for Settings → About and Report a problem.
import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'store.dart';

/// One time Foyer Home stopped without being asked to.
class Stop {
  Stop(this.time, this.kind, this.detail, {this.trace, this.memoryMb = 0});
  final DateTime time;
  final String kind; // "crashed", "froze"…
  final String detail; // Android's description, or the error
  final String? trace; // where it was, when known
  final int memoryMb;
}

/// Unexpected stops in the last two weeks, newest first.
final List<Stop> kStops = [];

/// Whether the run before this one ended unexpectedly.
bool kLastRunStopped = false;

/// The last messages of the run before this one.
List<String> kPrevLog = const [];

/// When this run started.
final DateTime kStarted = DateTime.now();

/// Whether Foyer Home is the tablet's home screen (null until known).
final ValueNotifier<bool?> kIsHome = ValueNotifier(null);

/// Android's reasons (ApplicationExitInfo), in words; empty for the expected ones (an update,
/// someone closing it, Foyer Home closing itself).
String stopKind(int reason) => switch (reason) {
      4 => 'crashed',
      5 => 'crashed (native code)',
      6 => 'froze and Android closed it',
      3 => 'was closed by Android to free memory',
      9 => 'was closed by Android for using too much',
      2 => 'was killed',
      7 => 'failed to start',
      12 => 'stopped when something it needs stopped',
      13 => 'was closed by Android',
      14 => 'was frozen by Android',
      0 => 'stopped for an unknown reason',
      _ => '',
    };

/// Reads the last run's messages and Android's record of how earlier runs ended. Call once at
/// start; quick, and never throws.
Future<void> startStops() async {
  try {
    final dir = File(await kChannel.invokeMethod<String>('updatePath') ?? '').parent;
    final log = File('${dir.path}/log.txt');
    if (await log.exists()) kPrevLog = (await log.readAsString()).split('\n').where((l) => l.isNotEmpty).toList();
    kLogFile = log;
    saveLogNow();

    final raw = await kChannel.invokeListMethod<Map<dynamic, dynamic>>('exits') ?? const [];
    final cutoff = DateTime.now().subtract(const Duration(days: 14));
    String? javaTrace;
    DateTime? javaTime;
    final crashFile = File('${dir.path}/last-crash.txt');
    if (await crashFile.exists()) {
      final parts = (await crashFile.readAsString()).split('\n');
      javaTime = DateTime.fromMillisecondsSinceEpoch(int.tryParse(parts.first) ?? 0);
      javaTrace = parts.skip(1).take(31).join('\n');
    }
    var first = true;
    for (final e in raw) {
      final time = DateTime.fromMillisecondsSinceEpoch((e['time'] as num?)?.toInt() ?? 0);
      final kind = stopKind((e['reason'] as num?)?.toInt() ?? -1);
      if (first) kLastRunStopped = kind.isNotEmpty;
      first = false;
      if (kind.isEmpty || time.isBefore(cutoff)) continue;
      var trace = e['trace'] as String?;
      if ((e['reason'] as num?)?.toInt() == 4 && javaTime != null && (javaTime.difference(time).inSeconds).abs() < 90) {
        trace = javaTrace;
      }
      kStops.add(Stop(time, kind, '${e['description'] ?? ''}'.trim(),
          trace: (trace ?? '').trim().isEmpty ? null : trace, memoryMb: ((e['pss'] as num?)?.toInt() ?? 0) ~/ 1024));
    }
    // older Android (no record): a crash on the Android side still leaves its note
    if (raw.isEmpty && javaTime != null && javaTime.isAfter(cutoff) && kPrevLog.isNotEmpty) {
      kStops.add(Stop(javaTime, 'crashed', javaTrace?.split('\n').elementAtOrNull(1) ?? '', trace: javaTrace));
      kLastRunStopped = true;
    }
    if (kLastRunStopped && kStops.isNotEmpty) {
      final s = kStops.first;
      logLine('Last time, Foyer Home ${s.kind} (${whenText(s.time)})${s.detail.isEmpty ? '' : ': ${s.detail}'}');
    }
  } catch (e) {
    logLine('Couldn\'t read why Foyer Home last stopped: $e');
  }
  await checkHome();
}

/// Checks again whether Foyer Home is the home screen (after coming back from Android's settings).
Future<void> checkHome() async {
  try {
    kIsHome.value = await kChannel.invokeMethod<bool>('isHome');
  } catch (_) {}
}

/// "Sun Dec 6, 3:12 AM", or "today, 3:12 AM"
String whenText(DateTime t, {bool h24 = false}) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(t.year, t.month, t.day);
  final d = day == today ? 'today' : (today.difference(day).inDays == 1 ? 'yesterday' : '${shortDay(t)} ${shortDate(t)}');
  return '$d, ${clockAt(t.hour * 60 + t.minute, h24)}';
}

/// The last [n] messages before the run ended.
Iterable<String> prevLogTail(int n) => kPrevLog.skip(max(0, kPrevLog.length - n));
