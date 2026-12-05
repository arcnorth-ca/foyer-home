// Updates straight from this repo's GitHub releases (the same way Foyer TV updates itself):
// the newest release's tag is the version (v1.1.0), and the FoyerHome.apk attached to it is
// downloaded and handed to Android's installer. Checked when the app starts and every 6 hours.
//
// While the repo is private, GitHub only answers with a read-only access token
// (Settings › Updates › GitHub access token). A public repo needs none.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'store.dart';

const kUpdateRepo = 'arcnorth-ca/foyer-home';

class UpdateInfo {
  UpdateInfo(this.version, this.url, this.notes, this.size);
  final String version;
  final String url;
  final String notes;
  final int size;
}

/// Set when a newer version is on GitHub.
final ValueNotifier<UpdateInfo?> kUpdate = ValueNotifier<UpdateInfo?>(null);

/// The version running now ("1.0.1"), once known.
final ValueNotifier<String> kVersion = ValueNotifier<String>('');

String cleanToken(String t) => t.replaceAll(RegExp(r'[^A-Za-z0-9_\-]'), '');

HttpClient _client() => HttpClient()
  ..connectionTimeout = const Duration(seconds: 8)
  ..userAgent = 'FoyerHome';

bool versionGreater(String a, String b) {
  List<int> p(String v) => v.split('.').map((e) => int.tryParse(e.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0).toList();
  final x = p(a), y = p(b);
  for (var i = 0; i < 4; i++) {
    final xi = i < x.length ? x[i] : 0, yi = i < y.length ? y[i] : 0;
    if (xi != yi) return xi > yi;
  }
  return false;
}

/// The newest release if it's newer than [current], otherwise null.
Future<UpdateInfo?> checkForUpdate(String current, String token) async {
  token = cleanToken(token);
  final c = _client();
  dynamic j;
  try {
    final req = await c.getUrl(Uri.https('api.github.com', '/repos/$kUpdateRepo/releases/latest'));
    req.headers.set('Accept', 'application/vnd.github+json');
    if (token.isNotEmpty) req.headers.set('Authorization', 'Bearer $token');
    final res = await req.close().timeout(const Duration(seconds: 12));
    final body = await res.transform(utf8.decoder).join();
    if (res.statusCode >= 400) throw HttpException('HTTP ${res.statusCode}');
    j = jsonDecode(body);
  } finally {
    c.close(force: true);
  }
  if (j is! Map) throw const FormatException('Unexpected reply from GitHub');
  var tag = '${j['tag_name'] ?? ''}';
  if (tag.startsWith('v') || tag.startsWith('V')) tag = tag.substring(1);
  tag = tag.split('+').first;
  if (current.isEmpty || !versionGreater(tag, current)) return null; // unknown version: don't guess
  Map? apk;
  for (final a in (j['assets'] as List? ?? const [])) {
    if (a is Map && '${a['name'] ?? ''}'.toLowerCase().endsWith('.apk')) {
      apk = a;
      break;
    }
  }
  if (apk == null) throw const FormatException('The newest release has no APK yet. Give GitHub a few minutes to build it.');
  // with a token, through the API (works for a private repo); otherwise the plain link
  final url = '${token.isNotEmpty ? apk['url'] : apk['browser_download_url']}';
  return UpdateInfo(tag, url, '${j['body'] ?? ''}', (apk['size'] as num?)?.toInt() ?? 0);
}

/// Downloads the APK (following GitHub's redirect without passing the token on) and starts
/// the install. Returns 'started', 'needsPermission' (Android asks to allow installs from
/// Foyer Home first; then try again) or 'error'.
Future<String> downloadAndInstall(UpdateInfo u, String token, void Function(double) onProgress) async {
  final path = await kChannel.invokeMethod<String>('updatePath') ?? '';
  if (path.isEmpty) return 'error';
  token = u.url.contains('/releases/download/') ? '' : cleanToken(token);
  final c = _client();
  try {
    var uri = Uri.parse(u.url);
    var done = false;
    for (var hop = 0; hop < 6 && !done; hop++) {
      final req = await c.getUrl(uri);
      req.followRedirects = false; // the token never goes to another host
      if (uri.host == 'api.github.com') {
        req.headers.set('Accept', 'application/octet-stream');
        if (token.isNotEmpty) req.headers.set('Authorization', 'Bearer $token');
      }
      final res = await req.close();
      if (res.isRedirect) {
        final loc = res.headers.value('location');
        await res.drain<void>();
        if (loc == null) throw const HttpException('Bad redirect');
        uri = uri.resolve(loc);
        continue;
      }
      if (res.statusCode >= 400) throw HttpException('HTTP ${res.statusCode}');
      final total = res.contentLength > 0 ? res.contentLength : u.size;
      var got = 0;
      final sink = File(path).openWrite();
      try {
        await for (final chunk in res) {
          sink.add(chunk);
          got += chunk.length;
          if (total > 0) onProgress((got / total).clamp(0.0, 1.0).toDouble());
        }
      } finally {
        await sink.close();
      }
      done = true;
    }
    if (!done) throw const HttpException('Too many redirects');
  } finally {
    c.close(force: true);
  }
  return await kChannel.invokeMethod<String>('installApk', {'path': path}) ?? 'error';
}

String updateError(Object e) {
  final m = '$e';
  debugPrint('Foyer Home: update failed: $m');
  if (m.contains('404')) {
    return "GitHub didn't find the releases. While the repo is private, add a read-only access token below.";
  }
  if (m.contains('401') || m.contains('403')) {
    return 'GitHub turned the request down. Check the access token, or try again in a while.';
  }
  if (m.contains('SocketException') || m.contains('Failed host lookup')) return 'No internet connection.';
  return m.replaceAll('FormatException: ', '').replaceAll('HttpException: ', '').replaceAll('Exception: ', '');
}

/// Release notes from GitHub (Markdown) as plain lines: "**Added**" → "Added", "- x" → "•  x".
String plainNotes(String md) {
  final out = <String>[];
  for (var line in md.split('\n')) {
    line = line.trimRight();
    if (line.startsWith('#')) line = line.replaceFirst(RegExp(r'^#+\s*'), '');
    if (line.startsWith('- ')) line = '•  ${line.substring(2)}';
    out.add(line.replaceAll('**', '').replaceAll('`', ''));
  }
  return out.join('\n').replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
}

/// Checks now and then; sets [kUpdate]. Quiet about errors (Settings shows them on demand).
class UpdateWatcher {
  UpdateWatcher(this.prefs);
  final Prefs prefs;
  Timer? _t;

  Future<void> start() async {
    kVersion.value = await appVersion();
    _t?.cancel();
    _t = Timer.periodic(const Duration(hours: 6), (_) => check());
    Timer(const Duration(seconds: 20), check);
  }

  Future<String?> check() async {
    if (!prefs.autoUpdateCheck && kUpdate.value == null) return null;
    try {
      kUpdate.value = await checkForUpdate(kVersion.value, prefs.githubToken);
      return null;
    } catch (e) {
      debugPrint('Foyer Home: update check failed: $e');
      return updateError(e);
    }
  }

  void stop() => _t?.cancel();
}
