// Settings → About → Report a problem: what someone helping would ask first (versions, the
// tablet, the connection, the house's size, settings, the last messages), in a message to send
// from the tablet's share sheet or copy. Tokens never go in, and Home Assistant's address is
// only described (home network or remote), not given.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'glass.dart';
import 'ha.dart';
import 'licenses.dart';
import 'stops.dart';
import 'store.dart';
import 'tiles.dart';
import 'update.dart';

/// The report's text. [what] is what the person says went wrong.
Future<String> buildReport(HaClient ha, String what, {Size? screen}) async {
  final p = ha.prefs;
  final dev = await deviceInfo();
  final house = ha.house();
  final rooms = [for (final f in house) ...f.rooms];
  int count(Kind k) => [for (final r in rooms) ...r.items].where((i) => i.kind == k).length;
  final url = Uri.tryParse(normBase(p.url));
  final host = url?.host ?? '';
  final local = RegExp(r'^(10\.|192\.168\.|172\.(1[6-9]|2\d|3[01])\.|127\.)').hasMatch(host) || host.endsWith('.local');
  String onOff(bool b) => b ? 'on' : 'off';
  String n(int count, String one, [String? many]) => '$count ${count == 1 ? one : (many ?? '${one}s')}';
  final version = kVersion.value.isEmpty ? '?' : kVersion.value;
  final device = [dev['manufacturer'], dev['model']].where((v) => v != null && '$v'.isNotEmpty).join(' ');
  final android = dev['release'] == null ? '' : ', Android ${dev['release']} (SDK ${dev['sdk']})';
  String dim() => !p.nightDim ? 'off' : '${clockAt(p.dimFrom, true)}–${clockAt(p.dimTo, true)}';

  final lines = <String>[
    'Foyer Home problem report',
    '',
    'What happened: ${what.trim().isEmpty ? '(not filled in)' : what.trim()}',
    '',
    'Foyer Home $version on ${device.isEmpty ? 'an unknown tablet' : device}$android'
        '${screen == null ? '' : ', screen ${screen.width.round()} x ${screen.height.round()}'}',
    'Home Assistant ${ha.haVersion.isEmpty ? '(version unknown)' : ha.haVersion}: ${ha.link.name}'
        '${ha.error.isEmpty ? '' : ' (${ha.error})'}',
    'Address: ${url?.scheme ?? '?'}, ${host.isEmpty ? 'not set' : (local ? 'on the home network' : 'remote')}'
        '${url != null && url.hasPort ? ', port ${url.port}' : ''} · units ${ha.tempUnit}',
    'House: ${n(house.length, 'floor')}, ${n(rooms.length, 'room')}, ${n(count(Kind.light), 'light')}, '
        '${n(count(Kind.climate), 'thermostat')}, ${n(count(Kind.plug), 'plug')}, ${n(count(Kind.lock), 'lock')} · '
        '${n(ha.automations.length, 'automation')} · ${p.hidden.length} hidden',
    'Settings: ${p.clock24 ? '24' : '12'}-hour clock, scenery ${p.scene.isEmpty ? 'by time of day' : p.scene}, '
        'forecast ${p.forecast} (${p.forecastSide}), holidays ${onOff(p.seasonal)}, Hilo ${onOff(p.hilo)}, '
        'back to the clock after ${p.idleSecs} s, night dim ${dim()}, PIN ${onOff(p.pin.isNotEmpty)}, '
        'update checks ${onOff(p.autoUpdateCheck)}',
    'Home screen: ${kIsHome.value == null ? '?' : (kIsHome.value! ? 'Foyer Home' : 'another app')} · '
        'running since ${whenText(kStarted, h24: p.clock24)}',
    '',
    if (kStops.isEmpty) 'Stopped unexpectedly: not in the last 2 weeks',
    if (kStops.isNotEmpty) ...[
      'Stopped unexpectedly (last 2 weeks):',
      for (final s in kStops)
        '  ${whenText(s.time, h24: p.clock24)}: ${s.kind}${s.detail.isEmpty ? '' : ' (${s.detail})'}'
            '${s.memoryMb > 0 ? ', using ${s.memoryMb} MB' : ''}',
      if (kStops.first.trace != null) ...['', 'Where it was (${whenText(kStops.first.time, h24: p.clock24)}):', ...kStops.first.trace!.split('\n').take(30)],
      if (kLastRunStopped && kPrevLog.isNotEmpty) ...['', 'Just before it stopped:', ...prevLogTail(25)],
    ],
    '',
    'Recent messages:',
    if (kLog.isEmpty) '(none)',
    ...kLog.skip(kLog.length > 40 ? kLog.length - 40 : 0),
  ];
  var text = lines.join('\n');
  // never let a token or Home Assistant's address through, even inside an error message
  for (final secret in [p.token.trim()]) {
    if (secret.length >= 8) text = text.replaceAll(secret, '[token]');
  }
  if (host.isNotEmpty && !local) text = text.replaceAll(host, '[home assistant]');
  return text;
}

Future<void> showReport(BuildContext context, HaClient ha) =>
    glassDialog<void>(context, (ctx) => ReportSheet(ha: ha), width: 720);

class ReportSheet extends StatefulWidget {
  const ReportSheet({super.key, required this.ha});
  final HaClient ha;

  @override
  State<ReportSheet> createState() => _ReportSheetState();
}

class _ReportSheetState extends State<ReportSheet> {
  final _what = TextEditingController();
  String _text = '';
  String _note = '';

  @override
  void initState() {
    super.initState();
    _what.addListener(_build);
    WidgetsBinding.instance.addPostFrameCallback((_) => _build());
  }

  @override
  void dispose() {
    _what.dispose();
    super.dispose();
  }

  Future<void> _build() async {
    final size = mounted ? MediaQuery.sizeOf(context) : null;
    final t = await buildReport(widget.ha, _what.text, screen: size);
    if (mounted) setState(() => _text = t);
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: _text));
    if (mounted) setState(() => _note = 'Copied. Paste it into an email or a message.');
  }

  Future<void> _share() async {
    final ok = await shareText('Foyer Home problem report', _text);
    if (!ok) await _copy();
  }

  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Report a problem', style: ts(26, weight: FontWeight.w700)),
        const SizedBox(height: 6),
        Text(
            "Say what went wrong; the rest is filled in for you. Nothing is sent until you send it. "
            'For help, copy it into a new issue at $kRepoUrl.',
            style: ts(16, color: kSoft, height: 1.4)),
        const SizedBox(height: 16),
        GlassField(controller: _what, hint: 'What happened? (e.g. the lock badge stays red)'),
        const SizedBox(height: 14),
        // shorter when the keyboard leaves less room
        Flexible(
          child: Container(
            constraints: const BoxConstraints(maxHeight: 250),
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0x33000000),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: const Color(0x1FFFFFFF)),
            ),
            child: SingleChildScrollView(
              child: SelectableText(_text.isEmpty ? 'Putting it together…' : _text, style: ts(13, color: kSoft, height: 1.45)),
            ),
          ),
        ),
        const SizedBox(height: 14),
        Row(children: [
          Expanded(child: Text(_note, style: ts(14.5, weight: FontWeight.w600, color: kPlug))),
          Pill(label: 'Close', onTap: () => Navigator.of(context).pop()),
          const SizedBox(width: 10),
          Pill(label: 'Copy', icon: Icons.copy_rounded, onTap: _text.isEmpty ? null : _copy),
          const SizedBox(width: 10),
          Pill(label: 'Send', icon: Icons.ios_share_rounded, picked: true, onTap: _text.isEmpty ? null : _share),
        ]),
      ]);
}
