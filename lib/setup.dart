// First run, like Foyer TV's: a welcome, then connecting to Home Assistant.
import 'package:flutter/material.dart';
import 'glass.dart';
import 'ha.dart';
import 'store.dart';
import 'tiles.dart';

class SetupScreen extends StatefulWidget {
  const SetupScreen({super.key, required this.prefs, required this.ha, this.step = 0});
  final Prefs prefs;
  final HaClient ha;
  final int step;
  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends State<SetupScreen> {
  late int _step = widget.step;
  final _url = TextEditingController();
  final _token = TextEditingController();
  bool _busy = false;
  bool _scanning = false;
  String _error = '';
  String _note = '';

  @override
  void initState() {
    super.initState();
    _url.text = widget.prefs.url;
  }

  @override
  void dispose() {
    _url.dispose();
    _token.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    final url = _url.text.trim(), token = _token.text.trim();
    if (url.isEmpty || token.isEmpty) {
      setState(() => _error = url.isEmpty ? 'Type the address of Home Assistant first.' : 'Paste the access token first.');
      return;
    }
    setState(() {
      _busy = true;
      _error = '';
    });
    final err = await HaClient.test(url, token);
    if (!mounted) return;
    if (err != null) {
      setState(() {
        _busy = false;
        _error = err;
      });
      return;
    }
    await widget.prefs.save((p) {
      p.url = normBase(url);
      p.token = token;
    });
    await widget.ha.restart();
  }

  Future<void> _scan() async {
    setState(() {
      _scanning = true;
      _error = '';
      _note = '';
    });
    final r = await scanTokenQr(context);
    if (!mounted) return;
    setState(() {
      _scanning = false;
      _error = r.error ?? '';
    });
    if (r.text == null) return; // cancelled, or it couldn't scan
    final q = readQr(r.text!);
    if (q.token != null) {
      _token.text = q.token!;
      if (_url.text.trim().isEmpty) {
        setState(() => _note = 'Got the token. Now type Home Assistant\'s address and tap Connect.');
      } else {
        setState(() => _note = 'Got the token.');
        await _connect();
      }
    } else if (q.url != null) {
      _url.text = q.url!;
      setState(() => _note = 'Got the address. Now the token.');
    } else {
      setState(() => _error = "That QR code doesn't have a Home Assistant token in it.");
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        resizeToAvoidBottomInset: true,
        body: NightBackdrop(
          child: SafeArea(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 400),
              child: _step == 0 ? _welcome() : _connectPage(),
            ),
          ),
        ),
      );

  Widget _welcome() => Stack(key: const ValueKey('welcome'), children: [
        Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const AppMark(size: 140),
            const SizedBox(height: 40),
            Text('Welcome to Foyer Home', textAlign: TextAlign.center, style: ts(64, weight: FontWeight.w700, height: 1.05)),
            const SizedBox(height: 18),
            Text('A calm wall panel for Home Assistant. Setup takes about 2 minutes.',
                textAlign: TextAlign.center, style: ts(22, weight: FontWeight.w400, color: kSoft)),
          ]),
        ),
        Positioned(
          right: 48,
          bottom: 40,
          child: Pill(label: "Let's start", picked: true, big: true, onTap: () => setState(() => _step = 1)),
        ),
      ]);

  Widget _connectPage() => SingleChildScrollView(
        key: const ValueKey('connect'),
        padding: const EdgeInsets.fromLTRB(64, 48, 64, 40),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 820),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Connect to Home Assistant', style: ts(46, weight: FontWeight.w700)),
              const SizedBox(height: 12),
              Text('Foyer Home talks to Home Assistant directly on your Wi-Fi. It needs two things.',
                  style: ts(20, weight: FontWeight.w400, color: kSoft)),
              const SizedBox(height: 34),
              Text('1.  Home Assistant\'s address', style: ts(20, weight: FontWeight.w600)),
              const SizedBox(height: 10),
              GlassField(controller: _url, hint: 'http://192.168.1.10:8123', keyboard: TextInputType.url),
              const SizedBox(height: 28),
              Text('2.  An access token', style: ts(20, weight: FontWeight.w600)),
              const SizedBox(height: 6),
              Text(
                'In Home Assistant: click your name (bottom left) → Security → Long-lived access tokens → Create token. '
                'Call it "Foyer Home", then scan its QR code, or copy it and paste it here.',
                style: ts(16, weight: FontWeight.w400, color: kSoft, height: 1.45),
              ),
              const SizedBox(height: 12),
              Row(children: [
                Expanded(
                  child: GlassField(controller: _token, hint: 'Paste the token', obscure: true, onSubmitted: (_) => _connect()),
                ),
                const SizedBox(width: 14),
                Pill(
                  label: _scanning ? 'Scanning…' : 'Scan QR code',
                  icon: Icons.qr_code_scanner,
                  big: true,
                  onTap: _busy || _scanning ? null : _scan,
                ),
              ]),
              const SizedBox(height: 22),
              if (_note.isNotEmpty && _error.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 18),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Icon(Icons.check_circle_outline, color: kPlug, size: 22),
                    const SizedBox(width: 10),
                    Expanded(child: Text(_note, style: ts(17, color: Colors.white, height: 1.35))),
                  ]),
                ),
              if (_error.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 18),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Icon(Icons.error_outline, color: kHeat, size: 22),
                    const SizedBox(width: 10),
                    Expanded(child: Text(_error, style: ts(17, color: kHeat, height: 1.35))),
                  ]),
                ),
              Row(children: [
                Pill(label: 'Back', onTap: _busy ? null : () => setState(() => _step = 0)),
                const Spacer(),
                _busy
                    ? Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 28),
                        child: Row(children: [
                          const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white)),
                          const SizedBox(width: 14),
                          Text('Checking…', style: ts(19, color: kSoft)),
                        ]),
                      )
                    : Pill(label: 'Connect', picked: true, big: true, onTap: _connect),
              ]),
            ]),
          ),
        ),
      );
}
