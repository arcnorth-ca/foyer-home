// An optional 4-digit PIN, so someone walking past the wall can't unlock the door, open
// Settings or change the automations. Settings → PIN turns it on and picks what asks for it.
// After the right PIN, Settings and automations don't ask again for a minute (unlocking always
// asks). Five wrong tries in a row lock the keypad for 30 seconds.
import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'glass.dart';
import 'store.dart';
import 'tiles.dart';

DateTime? _okUntil;
int _wrong = 0;
DateTime? _lockedUntil;

/// Forget the minute's grace (tests, and after the PIN changes).
void forgetPin() => _okUntil = null;

/// Asks for the PIN when [what] needs it. True when it's fine to go ahead.
Future<bool> checkPin(BuildContext context, Prefs p, PinFor what, {String? title}) async {
  if (!p.needsPin(what)) return true;
  if (what != PinFor.unlock && _okUntil != null && DateTime.now().isBefore(_okUntil!)) return true;
  final got = await _pad(
    context,
    title ??
        switch (what) {
          PinFor.unlock => 'PIN to unlock',
          PinFor.settings => 'PIN for Settings',
          PinFor.automations => 'PIN to change automations',
          PinFor.manage => 'Your current PIN',
        },
    (s) => s == p.pin,
  );
  if (got == null) return false;
  _okUntil = DateTime.now().add(const Duration(minutes: 1));
  return true;
}

/// Locking needs a yes; unlocking needs the PIN instead, when it's set to ask.
Future<bool> confirmLock(BuildContext context, Prefs p, String name, {required bool lock}) {
  if (!lock && p.needsPin(PinFor.unlock)) return checkPin(context, p, PinFor.unlock, title: 'PIN to unlock $name');
  return confirm(context, lock ? 'Lock $name?' : 'Unlock $name?', lock ? 'Lock' : 'Unlock');
}

/// A new PIN: typed, then typed again. The PIN, or null if cancelled.
Future<String?> askNewPin(BuildContext context) async {
  final first = await _pad(context, 'Pick a 4-digit PIN', null);
  if (first == null || !context.mounted) return null;
  return _pad(context, 'Type it again', (s) => s == first, wrongText: "That's not the same. Try again.");
}

Future<String?> _pad(BuildContext context, String title, bool Function(String)? check, {String? wrongText}) =>
    glassDialog<String>(context, (ctx) => PinPad(title: title, check: check, wrongText: wrongText), width: 420);

class PinPad extends StatefulWidget {
  const PinPad({super.key, required this.title, this.check, this.wrongText});
  final String title;
  final bool Function(String)? check; // null: any 4 digits (picking a new PIN)
  final String? wrongText;

  @override
  State<PinPad> createState() => _PinPadState();
}

class _PinPadState extends State<PinPad> with SingleTickerProviderStateMixin {
  String _typed = '';
  String _note = '';
  Timer? _tick;
  late final AnimationController _shake = AnimationController(vsync: this, duration: const Duration(milliseconds: 420));

  bool get _locked => _lockedUntil != null && DateTime.now().isBefore(_lockedUntil!);

  @override
  void initState() {
    super.initState();
    if (_locked) _waitOut();
  }

  @override
  void dispose() {
    _tick?.cancel();
    _shake.dispose();
    super.dispose();
  }

  void _waitOut() {
    _tick?.cancel();
    _tick = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return;
      if (!_locked) {
        t.cancel();
        setState(() => _note = '');
      } else {
        setState(() => _note = 'Too many tries. Try again in ${_lockedUntil!.difference(DateTime.now()).inSeconds + 1} s.');
      }
    });
    setState(() => _note = 'Too many tries. Try again in ${_lockedUntil!.difference(DateTime.now()).inSeconds + 1} s.');
  }

  void _key(String k) {
    if (_locked) return;
    HapticFeedback.selectionClick().catchError((Object _) {});
    setState(() {
      _note = '';
      if (k == '⌫') {
        if (_typed.isNotEmpty) _typed = _typed.substring(0, _typed.length - 1);
      } else if (_typed.length < 4) {
        _typed += k;
      }
    });
    if (_typed.length == 4) Future.delayed(const Duration(milliseconds: 120), _done);
  }

  void _done() {
    if (!mounted || _typed.length != 4) return;
    final check = widget.check;
    if (check == null || check(_typed)) {
      _wrong = 0;
      Navigator.of(context).pop(_typed);
      return;
    }
    _wrong++;
    HapticFeedback.heavyImpact().catchError((Object _) {});
    _shake.forward(from: 0);
    setState(() {
      _typed = '';
      _note = widget.wrongText ?? 'Wrong PIN';
    });
    if (_wrong >= 5) {
      _wrong = 0;
      _lockedUntil = DateTime.now().add(const Duration(seconds: 30));
      _waitOut();
    }
  }

  @override
  Widget build(BuildContext context) {
    final locked = _locked;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Text(widget.title, textAlign: TextAlign.center, style: ts(24, weight: FontWeight.w700)),
      const SizedBox(height: 18),
      AnimatedBuilder(
        animation: _shake,
        builder: (context, child) => Transform.translate(
          offset: Offset(sin(_shake.value * pi * 6) * 14 * (1 - _shake.value), 0),
          child: child,
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          for (var i = 0; i < 4; i++)
            AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              margin: const EdgeInsets.symmetric(horizontal: 9),
              width: 18,
              height: 18,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: i < _typed.length ? Colors.white : Colors.transparent,
                border: Border.all(color: Colors.white.withAlpha(170), width: 2),
              ),
            ),
        ]),
      ),
      SizedBox(
        height: 34,
        child: Center(
          child: Text(_note, textAlign: TextAlign.center, style: ts(15, weight: FontWeight.w600, color: kUnlocked)),
        ),
      ),
      for (final row in const [
        ['1', '2', '3'],
        ['4', '5', '6'],
        ['7', '8', '9'],
        ['', '0', '⌫'],
      ])
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (final k in row)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: k.isEmpty
                    ? const SizedBox(width: 76, height: 76)
                    : Press(
                        onTap: locked ? null : () => _key(k),
                        child: AnimatedOpacity(
                          duration: const Duration(milliseconds: 200),
                          opacity: locked ? 0.35 : 1,
                          child: Container(
                            width: 76,
                            height: 76,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: k == '⌫' ? Colors.transparent : Colors.white.withAlpha(30),
                              border: k == '⌫' ? null : Border.all(color: Colors.white.withAlpha(46)),
                            ),
                            child: k == '⌫'
                                ? const Icon(Icons.backspace_outlined, color: Colors.white, size: 26)
                                : Text(k, style: ts(30, weight: FontWeight.w600)),
                          ),
                        ),
                      ),
              ),
          ]),
        ),
      const SizedBox(height: 4),
      Pill(label: 'Cancel', onTap: () => Navigator.of(context).pop()),
    ]);
  }
}
