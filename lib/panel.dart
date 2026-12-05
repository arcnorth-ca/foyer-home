// The panel that slides in when you hold a tile (or the lock on the clock). It opens on the
// side away from the tile, so the tile stays in sight, lit up, while everything else blurs.
// Two tabs: Controls (on/off, brightness, colour, rename, hide) and Automations (the schedules
// that run it, and new ones). Moving between the list and a schedule slides within the panel.
import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'automations.dart';
import 'glass.dart';
import 'ha.dart';
import 'pin.dart';
import 'store.dart';
import 'tiles.dart';

int _lastTab = 1; // the tab it opened on last time (Automations to begin with)

/// A little haptic tap (never mind if the tablet can't).
void buzz(Future<void> Function() f) => f().catchError((Object _) {});

/// Opens the panel for [item]. [context] is the tile's: its place on screen is lit up.
Future<void> showItemPanel(BuildContext context, {required Item item, required HaClient ha, required String room}) {
  final box = context.findRenderObject();
  Rect? from;
  if (box is RenderBox && box.hasSize && box.attached) from = box.localToGlobal(Offset.zero) & box.size;
  buzz(HapticFeedback.mediumImpact);
  return Navigator.of(context).push(PageRouteBuilder<void>(
    opaque: false,
    transitionDuration: const Duration(milliseconds: 360),
    reverseTransitionDuration: const Duration(milliseconds: 260),
    pageBuilder: (ctx, a, _) => _PanelPage(item: item, ha: ha, room: room, from: from, animation: a),
  ));
}

/// "Living Room Lights": the room and the tile's name, for sentences.
String _labelFor(Item item, String room) {
  final n = item.name;
  if (room.isEmpty || n.toLowerCase().startsWith(room.toLowerCase())) return n;
  return '$room $n';
}

class _PanelPage extends StatefulWidget {
  const _PanelPage({required this.item, required this.ha, required this.room, required this.from, required this.animation});
  final Item item;
  final HaClient ha;
  final String room;
  final Rect? from;
  final Animation<double> animation;

  @override
  State<_PanelPage> createState() => _PanelPageState();
}

class _PanelPageState extends State<_PanelPage> {
  int _tab = _lastTab;
  Schedule? _editing; // a schedule open to change (or a new one)
  Automation? _viewing; // one made in Home Assistant, opened to look at
  String _flash = ''; // "Saved", for a moment, at the top of the list
  Timer? _idle, _flashTimer;

  HaClient get ha => widget.ha;
  Item get item => widget.item;
  String get _label => _labelFor(item, widget.room);

  @override
  void initState() {
    super.initState();
    _poke(notify: false);
  }

  @override
  void dispose() {
    _idle?.cancel();
    _flashTimer?.cancel();
    super.dispose();
  }

  /// A touch: keep the panel (and the screen under it) awake; close by itself when left alone.
  void _poke({bool notify = true}) {
    if (notify) kTouched.value++;
    _idle?.cancel();
    final s = ha.prefs.idleSecs;
    if (s > 0) _idle = Timer(Duration(seconds: max(120, s * 3)), _close);
  }

  void _close() {
    if (mounted) Navigator.of(context).maybePop();
  }

  void _done(String message) {
    setState(() {
      _editing = null;
      _viewing = null;
      _flash = message;
    });
    _flashTimer?.cancel();
    _flashTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _flash = '');
    });
  }

  void _open(Automation a) {
    final s = a.config == null ? null : fromConfig(a.config!, configId: a.configId);
    setState(() {
      if (s != null && s.entity == item.ent.id) {
        _editing = s;
      } else {
        _viewing = a;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final a = CurvedAnimation(parent: widget.animation, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);
    final size = MediaQuery.sizeOf(context);
    final from = widget.from;
    final onLeft = from != null && from.center.dx > size.width / 2;
    final w = min(548.0, size.width - 32);
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _poke(),
      child: Stack(children: [
        // everything else blurs and darkens; the tile stays sharp
        Positioned.fill(
          child: GestureDetector(
            onTap: _close,
            child: AnimatedBuilder(
              animation: a,
              builder: (context, _) => ClipPath(
                clipper: _Hole(from?.inflate(2)),
                child: BackdropFilter(
                  filter: ui.ImageFilter.blur(sigmaX: 10 * a.value, sigmaY: 10 * a.value),
                  child: ColoredBox(color: Color.fromARGB((125 * a.value).round(), 4, 6, 16)),
                ),
              ),
            ),
          ),
        ),
        if (from != null)
          Positioned.fromRect(
            rect: from.inflate(3),
            child: IgnorePointer(
              child: FadeTransition(
                opacity: a,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(25),
                    border: Border.all(color: Colors.white, width: 2.5),
                    boxShadow: [BoxShadow(color: Colors.white.withAlpha(46), blurRadius: 34, spreadRadius: 4)],
                  ),
                ),
              ),
            ),
          ),
        Positioned(
          top: 16,
          bottom: 16,
          left: onLeft ? 16 : null,
          right: onLeft ? null : 16,
          width: w,
          child: SlideTransition(
            position: Tween(begin: Offset(onLeft ? -1.08 : 1.08, 0), end: Offset.zero).animate(a),
            child: _sheet(),
          ),
        ),
      ]),
    );
  }

  Widget _sheet() => Material(
        type: MaterialType.transparency,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(32),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xF0282F52), Color(0xF4131628)],
            ),
            border: Border.all(color: const Color(0x2EFFFFFF)),
            boxShadow: const [BoxShadow(color: Color(0x73000000), blurRadius: 40, offset: Offset(0, 8))],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(32),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 22, 24, 20),
              child: AnimatedBuilder(
                animation: ha,
                builder: (context, _) => AnimatedSwitcher(
                  duration: const Duration(milliseconds: 300),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  layoutBuilder: (current, previous) =>
                      Stack(fit: StackFit.expand, children: [...previous, if (current != null) current]),
                  transitionBuilder: (child, anim) {
                    final deeper = child.key != const ValueKey('main');
                    return FadeTransition(
                      opacity: anim,
                      child: SlideTransition(
                        position: Tween(begin: Offset(deeper ? 0.14 : -0.14, 0), end: Offset.zero).animate(anim),
                        child: child,
                      ),
                    );
                  },
                  child: _editing != null
                      ? ScheduleEditor(
                          key: const ValueKey('edit'),
                          initial: _editing!,
                          item: item,
                          ha: ha,
                          label: _label,
                          crumb: [item.name, if (widget.room.isNotEmpty) widget.room].join(' · '),
                          onBack: () => setState(() => _editing = null),
                          onDone: _done,
                        )
                      : _viewing != null
                          ? _AutomationView(
                              key: const ValueKey('view'),
                              automation: _viewing!,
                              ha: ha,
                              onBack: () => setState(() => _viewing = null),
                            )
                          : _main(),
                ),
              ),
            ),
          ),
        ),
      );

  Widget _main() {
    final e = ha.states[item.ent.id] ?? item.ent;
    // schedules by time of day, then the ones made in Home Assistant
    final mine = ha.automationsFor(e.id);
    int at(Automation a) {
      final s = a.config == null ? null : fromConfig(a.config!);
      return s?.minutes ?? 99999;
    }
    mine.sort((x, y) => at(x).compareTo(at(y)));
    return Column(key: const ValueKey('main'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _Header(item: item, ent: e, room: widget.room, ha: ha, onClose: _close),
      const SizedBox(height: 18),
      _Tabs(
        tab: _tab,
        count: mine.length,
        onTab: (t) => setState(() => _tab = _lastTab = t),
      ),
      const SizedBox(height: 16),
      Expanded(
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 220),
          child: _tab == 0
              ? TileControls(key: const ValueKey('controls'), item: item, ha: ha, onHidden: _close)
              : _list(mine),
        ),
      ),
    ]);
  }

  Widget _list(List<Automation> mine) {
    final have = [
      for (final a in mine)
        if (a.config != null) fromConfig(a.config!, configId: a.configId)
    ].whereType<Schedule>().toList();
    final ideas = ideasFor(item, have, fahrenheit: ha.fahrenheit);
    final kind = switch (item.kind) {
      Kind.light => 'these lights',
      Kind.climate => 'this thermostat',
      Kind.plug => 'this plug',
      Kind.lock => 'this lock',
    };
    return ListView(key: const ValueKey('automations'), padding: EdgeInsets.zero, children: [
      AnimatedSize(
        duration: const Duration(milliseconds: 220),
        child: _flash.isEmpty
            ? const SizedBox(width: double.infinity)
            : Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Row(children: [
                  const Icon(Icons.check_circle_rounded, color: kPlug, size: 22),
                  const SizedBox(width: 10),
                  Text(_flash, style: ts(16, weight: FontWeight.w600)),
                ]),
              ),
      ),
      if (!ha.automationsLoaded)
        Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Text('Looking in Home Assistant…', style: ts(15, color: kSoft)),
        )
      else if (mine.isEmpty)
        Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Text('Nothing runs here on a schedule yet.', style: ts(15, color: kSoft)),
        ),
      for (final a in mine) _AutomationCard(automation: a, ha: ha, label: _label, onOpen: () => _open(a)),
      const SizedBox(height: 4),
      Press(
        onTap: () => setState(() => _editing = newSchedule(item, fahrenheit: ha.fahrenheit)),
        child: Container(
          height: 50,
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(999)),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            const Icon(Icons.add_rounded, color: kInk, size: 22),
            const SizedBox(width: 8),
            Text('New schedule', style: ts(16.5, weight: FontWeight.w700, color: kInk)),
          ]),
        ),
      ),
      if (ideas.isNotEmpty) ...[
        const SizedBox(height: 22),
        Text('IDEAS FOR ${kind.toUpperCase()}', style: ts(12, weight: FontWeight.w700, color: kFaint, letterSpacing: 1.5)),
        const SizedBox(height: 10),
        for (final (text, s) in ideas)
          _IdeaRow(text: text, night: _night(s.minutes), onAdd: () => setState(() => _editing = s.copy())),
      ],
      const SizedBox(height: 16),
      Text(
        'Saved in Home Assistant, so they keep running even when the tablet is off.',
        style: ts(12.5, color: kFaint, height: 1.4),
      ),
    ]);
  }
}

bool _night(int minutes) => minutes >= 20 * 60 || minutes < 5 * 60;

/// Everything but [hole]: what the blur covers.
class _Hole extends CustomClipper<Path> {
  _Hole(this.hole);
  final Rect? hole;

  @override
  Path getClip(Size size) {
    final p = Path()..addRect(Offset.zero & size);
    final h = hole;
    if (h == null) return p;
    return Path.combine(PathOperation.difference, p, Path()..addRRect(RRect.fromRectAndRadius(h, const Radius.circular(24))));
  }

  @override
  bool shouldReclip(_Hole old) => old.hole != hole;
}

// ------------------------------------------------------------------ the top of the panel

class _Header extends StatelessWidget {
  const _Header({required this.item, required this.ent, required this.room, required this.ha, required this.onClose});
  final Item item;
  final Ent ent;
  final String room;
  final HaClient ha;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final e = ent;
    final (IconData icon, Color color, bool lit, String state) = switch (item.kind) {
      Kind.light => (Icons.lightbulb, kWarm, e.on, e.on ? (e.dimmable ? 'On · ${e.brightnessPct}%' : 'On') : 'Off'),
      Kind.climate => (
          Icons.local_fire_department_outlined,
          kHeat,
          e.heating,
          [if (e.current != null) '${deg(e.current!)}° now', if (e.target != null) 'set to ${deg(e.target!)}°'].join(' · '),
        ),
      Kind.plug => (plugIcon(item.name), kPlug, e.on, e.on ? 'On' : 'Off'),
      Kind.lock => (e.locked ? Icons.lock_rounded : Icons.lock_open_rounded, e.locked ? kLocked : kUnlocked, true, e.locked ? 'Locked' : 'Unlocked'),
    };
    final sub = [if (room.isNotEmpty) room, e.unavailable ? 'Unavailable' : state].where((s) => s.isNotEmpty).join(' · ');
    return Row(children: [
      AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        width: 52,
        height: 52,
        decoration: BoxDecoration(shape: BoxShape.circle, color: lit ? color : Colors.white.withAlpha(30)),
        child: Icon(icon, color: lit ? kInk : Colors.white, size: 26),
      ),
      const SizedBox(width: 14),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(item.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(24, weight: FontWeight.w700, height: 1.15)),
          const SizedBox(height: 2),
          Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14, color: kSoft)),
        ]),
      ),
      _RoundIcon(icon: Icons.close_rounded, onTap: onClose),
    ]);
  }
}

class _RoundIcon extends StatelessWidget {
  const _RoundIcon({required this.icon, required this.onTap});
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Press(
        onTap: onTap,
        child: Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.white.withAlpha(30),
            border: Border.all(color: Colors.white.withAlpha(46)),
          ),
          child: Icon(icon, color: Colors.white, size: 21),
        ),
      );
}

/// Two (or more) choices side by side; the picked one is a white pill.
class Seg<T> extends StatelessWidget {
  const Seg({super.key, required this.options, required this.value, required this.onChanged});
  final List<(T, String, IconData?)> options;
  final T value;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(999),
          gradient: LinearGradient(colors: [Colors.white.withAlpha(46), Colors.white.withAlpha(18)]),
          border: Border.all(color: Colors.white.withAlpha(46)),
        ),
        child: Row(children: [
          for (final (v, label, icon) in options)
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onChanged(v),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(999),
                    color: v == value ? Colors.white : Colors.transparent,
                  ),
                  child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    if (icon != null) ...[
                      Icon(icon, size: 18, color: v == value ? kInk : Colors.white),
                      const SizedBox(width: 7),
                    ],
                    Flexible(
                      child: Text(label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: ts(15, weight: FontWeight.w600, color: v == value ? kInk : Colors.white.withAlpha(220))),
                    ),
                  ]),
                ),
              ),
            ),
        ]),
      );
}

class _Tabs extends StatelessWidget {
  const _Tabs({required this.tab, required this.count, required this.onTab});
  final int tab;
  final int count;
  final ValueChanged<int> onTab;

  @override
  Widget build(BuildContext context) => Seg<int>(
        options: [
          (0, 'Controls', Icons.tune_rounded),
          (1, count > 0 ? 'Automations · $count' : 'Automations', Icons.bolt),
        ],
        value: tab,
        onChanged: onTab,
      );
}

/// An on/off switch in the panel's style.
class GlassSwitch extends StatelessWidget {
  const GlassSwitch({super.key, required this.value, this.onChanged});
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onChanged == null ? null : () => onChanged!(!value),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          width: 50,
          height: 30,
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            color: value ? const Color(0xFF5B7CFA) : Colors.white.withAlpha(50),
          ),
          child: AnimatedAlign(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOut,
            alignment: value ? Alignment.centerRight : Alignment.centerLeft,
            child: Container(width: 24, height: 24, decoration: const BoxDecoration(shape: BoxShape.circle, color: Colors.white)),
          ),
        ),
      );
}

BoxDecoration _card([double radius = 20]) => BoxDecoration(
      borderRadius: BorderRadius.circular(radius),
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Colors.white.withAlpha(46), Colors.white.withAlpha(16)],
      ),
      border: Border.all(color: Colors.white.withAlpha(42)),
    );

// ------------------------------------------------------------------ the list

class _AutomationCard extends StatelessWidget {
  const _AutomationCard({required this.automation, required this.ha, required this.label, required this.onOpen});
  final Automation automation;
  final HaClient ha;
  final String label;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final a = automation;
    final st = ha.states[a.entityId];
    final h24 = ha.prefs.clock24;
    final s = a.config == null ? null : fromConfig(a.config!, configId: a.configId);
    final pending = a.entityId.startsWith('pending.');
    final title = s != null ? displayName(s, label, h24) : '${a.config?['alias'] ?? st?.friendly ?? 'Automation'}';
    final n = a.touches.length;
    final sub = s != null ? scheduleLine(s, h24) : 'Made in Home Assistant · ${n <= 1 ? 'just this' : '$n things'}';
    final ran = pending ? 'Saving to Home Assistant…' : lastRan(st?.attrs['last_triggered'], h24);
    final on = st == null || st.state == 'on';
    final (IconData icon, Color tint) = s == null
        ? (Icons.home_outlined, Colors.white)
        : (_night(s.minutes) ? (Icons.bedtime_outlined, kCool) : (Icons.wb_sunny_outlined, kWarm));
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Press(
        onTap: onOpen,
        scale: 0.98,
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 200),
          opacity: on ? 1 : 0.6,
          child: Container(
            padding: const EdgeInsets.fromLTRB(14, 13, 16, 13),
            decoration: _card(),
            child: Row(children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(13), color: tint.withAlpha(40)),
                child: Icon(icon, color: tint, size: 22),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Flexible(
                      child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(16.5, weight: FontWeight.w700)),
                    ),
                    if (s == null)
                      Container(
                        margin: const EdgeInsets.only(left: 8),
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: Colors.white.withAlpha(70)),
                        ),
                        child: Text('Home Assistant', style: ts(11, weight: FontWeight.w600, color: kSoft)),
                      ),
                  ]),
                  const SizedBox(height: 2),
                  Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(13.5, color: kSoft)),
                  const SizedBox(height: 2),
                  Text(ran, style: ts(12, color: kFaint)),
                ]),
              ),
              const SizedBox(width: 10),
              GlassSwitch(
                value: on,
                onChanged: pending
                    ? null
                    : (v) async {
                        if (await checkPin(context, ha.prefs, PinFor.automations)) ha.setAutomationOn(a.entityId, v);
                      },
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

class _IdeaRow extends StatelessWidget {
  const _IdeaRow({required this.text, required this.night, required this.onAdd});
  final String text;
  final bool night;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Press(
          onTap: onAdd,
          scale: 0.98,
          child: Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            decoration: _card(18),
            child: Row(children: [
              Icon(night ? Icons.bedtime_outlined : Icons.wb_sunny_outlined, size: 20, color: kSoft),
              const SizedBox(width: 12),
              Expanded(child: Text(text, style: ts(15, weight: FontWeight.w600))),
              const Icon(Icons.add_rounded, size: 19, color: kWarm),
              const SizedBox(width: 3),
              Text('Add', style: ts(14, weight: FontWeight.w700, color: kWarm)),
            ]),
          ),
        ),
      );
}

// ------------------------------------------------------------------ one made in Home Assistant

class _AutomationView extends StatelessWidget {
  const _AutomationView({super.key, required this.automation, required this.ha, required this.onBack});
  final Automation automation;
  final HaClient ha;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final a = automation;
    final st = ha.states[a.entityId];
    final on = st == null || st.state == 'on';
    final name = '${a.config?['alias'] ?? st?.friendly ?? 'Automation'}';
    final touches = [for (final id in a.touches) ha.labelOf(id)]..sort();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        _RoundIcon(icon: Icons.arrow_back_rounded, onTap: onBack),
        const SizedBox(width: 12),
        Expanded(child: Text('Made in Home Assistant', style: ts(14, weight: FontWeight.w600, color: kSoft))),
        Pill(
          label: 'Run now',
          icon: Icons.play_arrow_rounded,
          onTap: () async {
            if (await checkPin(context, ha.prefs, PinFor.automations)) ha.runAutomation(a.entityId);
          },
        ),
      ]),
      const SizedBox(height: 16),
      Text(name, style: ts(26, weight: FontWeight.w800, height: 1.15)),
      const SizedBox(height: 6),
      Text(lastRan(st?.attrs['last_triggered'], ha.prefs.clock24), style: ts(13, color: kFaint)),
      const SizedBox(height: 18),
      Container(
        padding: const EdgeInsets.all(16),
        decoration: _card(),
        child: Text(
          "This one does more than a schedule, so it's changed in Home Assistant "
          '(Settings → Automations & scenes). Here you can switch it on and off, or run it now.',
          style: ts(15, color: kSoft, height: 1.45),
        ),
      ),
      if (touches.isNotEmpty) ...[
        const SizedBox(height: 20),
        Text('IT RUNS', style: ts(12, weight: FontWeight.w700, color: kFaint, letterSpacing: 1.5)),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, children: [for (final t in touches) Pill(label: t)]),
      ],
      const Spacer(),
      Row(children: [
        Text(on ? 'On' : 'Off', style: ts(17, weight: FontWeight.w700)),
        const SizedBox(width: 12),
        GlassSwitch(
          value: on,
          onChanged: (v) async {
            if (await checkPin(context, ha.prefs, PinFor.automations)) ha.setAutomationOn(a.entityId, v);
          },
        ),
      ]),
    ]);
  }
}

// ------------------------------------------------------------------ making or changing a schedule

class ScheduleEditor extends StatefulWidget {
  const ScheduleEditor({
    super.key,
    required this.initial,
    required this.item,
    required this.ha,
    required this.label,
    required this.crumb,
    required this.onBack,
    required this.onDone,
  });
  final Schedule initial;
  final Item item;
  final HaClient ha;
  final String label; // "Living Room Lights"
  final String crumb; // "Lights · Living Room"
  final VoidCallback onBack;
  final void Function(String message) onDone;

  @override
  State<ScheduleEditor> createState() => _ScheduleEditorState();
}

class _ScheduleEditorState extends State<ScheduleEditor> {
  late final Schedule s = widget.initial.copy();
  late bool _custom = _isCustom();
  bool _busy = false;
  String _error = '';
  String _note = '';

  HaClient get ha => widget.ha;
  bool get h24 => ha.prefs.clock24;
  bool get isNew => widget.initial.configId == null;

  /// A name you gave it (rather than the one Foyer Home wrote).
  bool _isCustom() {
    final n = widget.initial.name;
    if (n == null || n.trim().isEmpty) return false;
    return n != autoName(widget.initial, widget.label, false) && n != autoName(widget.initial, widget.label, true);
  }

  String get _title => _custom ? s.name! : shortTitle(s, h24);

  String? get _entityId {
    for (final a in ha.automations.values) {
      if (a.configId == s.configId && !a.entityId.startsWith('pending.')) return a.entityId;
    }
    return null;
  }

  Future<void> _rename() async {
    final v = await askText(context, 'Name this schedule', _title, hint: shortTitle(s, h24));
    if (v == null || !mounted) return;
    setState(() {
      if (v.trim().isEmpty) {
        _custom = false;
        s.name = null;
      } else {
        _custom = true;
        s.name = v.trim();
      }
    });
  }

  /// Unlocking schedules ask for the unlock PIN; the rest for the automations one.
  Future<bool> _pinOk() {
    final p = ha.prefs;
    final what = s.act == Act.unlock && p.needsPin(PinFor.unlock) ? PinFor.unlock : PinFor.automations;
    return checkPin(context, p, what);
  }

  Future<void> _save() async {
    if (!await _pinOk() || !mounted) return;
    setState(() {
      _busy = true;
      _error = '';
    });
    final alias = _custom ? s.name!.trim() : autoName(s, widget.label, h24);
    final id = s.configId ?? 'foyer_${DateTime.now().millisecondsSinceEpoch}';
    final err = await ha.saveAutomation(id, toConfig(s, alias), {s.entity});
    if (!mounted) return;
    if (err != null) {
      setState(() {
        _busy = false;
        _error = err;
      });
      return;
    }
    widget.onDone(isNew ? 'Saved in Home Assistant' : 'Changes saved');
  }

  Future<void> _delete() async {
    final id = s.configId;
    if (id == null) return;
    if (!await checkPin(context, ha.prefs, PinFor.automations) || !mounted) return;
    final ok = await confirm(context, 'Delete "$_title"? It goes from Home Assistant too.', 'Delete');
    if (!ok || !mounted) return;
    setState(() {
      _busy = true;
      _error = '';
    });
    final err = await ha.deleteAutomation(id);
    if (!mounted) return;
    if (err != null) {
      setState(() {
        _busy = false;
        _error = err;
      });
      return;
    }
    widget.onDone('Deleted');
  }

  @override
  Widget build(BuildContext context) {
    final run = _entityId;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        _RoundIcon(icon: Icons.arrow_back_rounded, onTap: widget.onBack),
        const SizedBox(width: 12),
        Expanded(
          child: Text(widget.crumb, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14, weight: FontWeight.w600, color: kSoft)),
        ),
        if (!isNew && run != null)
          Pill(
            label: 'Run now',
            icon: Icons.play_arrow_rounded,
            onTap: () async {
              if (!await _pinOk()) return;
              final ok = await ha.runAutomation(run);
              if (mounted) setState(() => _note = ok ? 'Ran it just now' : "Home Assistant didn't run it");
            },
          ),
      ]),
      const SizedBox(height: 14),
      Press(
        onTap: _rename,
        scale: 0.99,
        child: Row(children: [
          Flexible(child: Text(_title, maxLines: 2, style: ts(26, weight: FontWeight.w800, height: 1.12))),
          const SizedBox(width: 10),
          const Icon(Icons.edit_outlined, size: 19, color: kFaint),
        ]),
      ),
      const SizedBox(height: 6),
      Text(sentence(s, widget.label, h24), style: ts(15, color: kSoft, height: 1.4)),
      const SizedBox(height: 3),
      Text(
        _note.isNotEmpty ? _note : (isNew ? 'New · goes to Home Assistant when you save' : 'Made on Foyer Home · saved in Home Assistant'),
        style: ts(12.5, color: kFaint),
      ),
      const SizedBox(height: 14),
      Expanded(
        child: ListView(padding: EdgeInsets.zero, children: [
          _Section(n: 1, title: 'When', child: _TimeStepper(minutes: s.minutes, h24: h24, onChanged: (m) => setState(() => s.minutes = m))),
          const SizedBox(height: 10),
          _Section(
            n: 2,
            title: 'Only on',
            child: _Days(days: s.days, onChanged: (d) => setState(() => s.days = d)),
          ),
          const SizedBox(height: 10),
          _Section(n: 3, title: 'Then', child: _then()),
        ]),
      ),
      if (_error.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Text(_error, style: ts(14, color: const Color(0xFFFF8F8F), height: 1.35)),
        ),
      const SizedBox(height: 12),
      Row(children: [
        if (!isNew)
          Press(
            onTap: _busy ? null : _delete,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
              child: Row(children: [
                const Icon(Icons.delete_outline_rounded, color: Color(0xFFFF8F8F), size: 21),
                const SizedBox(width: 6),
                Text('Delete', style: ts(15.5, weight: FontWeight.w600, color: const Color(0xFFFF8F8F))),
              ]),
            ),
          ),
        const Spacer(),
        Pill(label: 'Cancel', onTap: widget.onBack),
        const SizedBox(width: 10),
        Pill(
          label: _busy ? 'Saving…' : 'Save',
          icon: Icons.check_rounded,
          picked: true,
          onTap: _busy || s.days.isEmpty ? null : _save,
        ),
      ]),
    ]);
  }

  Widget _then() {
    final item = widget.item;
    final e = ha.states[item.ent.id] ?? item.ent;
    final (IconData icon, Color color) = switch (item.kind) {
      Kind.light => (Icons.lightbulb, kWarm),
      Kind.climate => (Icons.local_fire_department_outlined, kHeat),
      Kind.plug => (plugIcon(item.name), kPlug),
      Kind.lock => (Icons.lock_rounded, kLocked),
    };
    final who = Row(children: [
      Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), color: color),
        child: Icon(icon, size: 20, color: kInk),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(item.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(15.5, weight: FontWeight.w700)),
          if (widget.crumb.contains(' · '))
            Text(widget.crumb.split(' · ').last, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(12.5, color: kFaint)),
        ]),
      ),
    ]);
    if (item.kind == Kind.light || item.kind == Kind.plug) {
        final dim = item.kind == Kind.light && e.dimmable;
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: who),
            SizedBox(
              width: 230,
              child: Seg<Act>(
                options: const [(Act.on, 'Turn on', null), (Act.off, 'Turn off', null)],
                value: s.act,
                onChanged: (v) => setState(() {
                  s.act = v;
                  if (v == Act.on && dim) s.brightness ??= 100;
                }),
              ),
            ),
          ]),
          if (dim && s.act == Act.on) ...[
            const SizedBox(height: 10),
            Row(children: [
              SizedBox(width: 84, child: Text('Brightness', style: ts(13.5, color: kSoft))),
              Expanded(
                child: SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 12,
                    activeTrackColor: kWarm,
                    inactiveTrackColor: Colors.white.withAlpha(40),
                    thumbColor: Colors.white,
                    overlayColor: Colors.white.withAlpha(30),
                    thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 12),
                  ),
                  child: Slider(
                    value: (s.brightness ?? 100).toDouble().clamp(1, 100),
                    min: 1,
                    max: 100,
                    onChanged: (v) => setState(() => s.brightness = v.round()),
                  ),
                ),
              ),
              SizedBox(
                width: 48,
                child: Text('${s.brightness ?? 100}%', textAlign: TextAlign.right, style: ts(16, weight: FontWeight.w700)),
              ),
            ]),
          ],
        ]);
    }
    if (item.kind == Kind.climate) {
        final st = e.step <= 0 ? 0.5 : e.step;
        void bump(int dir) => setState(() {
              final t = ((s.temp ?? (ha.fahrenheit ? 68 : 20)) + dir * st).clamp(e.minT, e.maxT).toDouble();
              s.temp = (t / st).round() * st;
            });
        return Row(children: [
          Expanded(child: who),
          Container(
            width: 210,
            padding: const EdgeInsets.all(5),
            decoration: _card(18),
            child: Row(children: [
              _StepKey(icon: Icons.remove_rounded, onStep: () => bump(-1)),
              Expanded(
                child: Text('${deg(s.temp ?? (ha.fahrenheit ? 68 : 20))}°',
                    textAlign: TextAlign.center, style: ts(26, weight: FontWeight.w800, height: 1)),
              ),
              _StepKey(icon: Icons.add_rounded, onStep: () => bump(1)),
            ]),
          ),
        ]);
    }
    // a lock
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: who),
            SizedBox(
              width: 230,
              child: Seg<Act>(
                options: const [(Act.lock, 'Lock', Icons.lock_rounded), (Act.unlock, 'Unlock', Icons.lock_open_rounded)],
                value: s.act,
                onChanged: (v) => setState(() => s.act = v),
              ),
            ),
          ]),
          if (s.act == Act.unlock)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text('It will unlock the door by itself at this time.', style: ts(13.5, color: kUnlocked)),
            ),
        ]);
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.n, required this.title, required this.child});
  final int n;
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(16, 13, 16, 15),
        decoration: _card(22),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Container(
              width: 21,
              height: 21,
              alignment: Alignment.center,
              decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withAlpha(40)),
              child: Text('$n', style: ts(11.5, weight: FontWeight.w700)),
            ),
            const SizedBox(width: 9),
            Text(title.toUpperCase(), style: ts(12, weight: FontWeight.w700, color: kFaint, letterSpacing: 1.5)),
          ]),
          const SizedBox(height: 12),
          child,
        ]),
      );
}

/// − 10:00 PM +: tap for 5 minutes, hold to move faster.
class _TimeStepper extends StatelessWidget {
  const _TimeStepper({required this.minutes, required this.h24, required this.onChanged});
  final int minutes;
  final bool h24;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final text = clockAt(minutes, h24);
    final (main, half) = h24 ? (text, '') : (text.substring(0, text.length - 3), text.substring(text.length - 2));
    void by(int d) => onChanged(((minutes + d) % 1440 + 1440) % 1440);
    return Container(
      padding: const EdgeInsets.all(6),
      decoration: _card(18),
      child: Row(children: [
        _StepKey(icon: Icons.remove_rounded, big: true, onStep: () => by(-5), onFast: (n) => by(-_fast(n))),
        Expanded(
          child: Column(children: [
            Row(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
              Text(main, style: ts(40, weight: FontWeight.w800, height: 1.05)),
              if (half.isNotEmpty) ...[
                const SizedBox(width: 6),
                Text(half, style: ts(20, weight: FontWeight.w700)),
              ],
            ]),
            const SizedBox(height: 3),
            Text('Hold − or + to move faster', style: ts(12, color: kFaint)),
          ]),
        ),
        _StepKey(icon: Icons.add_rounded, big: true, onStep: () => by(5), onFast: (n) => by(_fast(n))),
      ]),
    );
  }

  /// How far each repeat goes while held: 5 minutes, then 15, then half an hour.
  static int _fast(int n) => n < 6 ? 5 : (n < 18 ? 15 : 30);
}

/// A − or + key: one step per tap; held, it repeats (faster the longer it's held).
class _StepKey extends StatefulWidget {
  const _StepKey({required this.icon, required this.onStep, this.onFast, this.big = false});
  final IconData icon;
  final VoidCallback onStep;
  final void Function(int n)? onFast;
  final bool big;
  @override
  State<_StepKey> createState() => _StepKeyState();
}

class _StepKeyState extends State<_StepKey> {
  Timer? _wait, _repeat;
  bool _down = false;
  int _n = 0;

  void _start() {
    setState(() => _down = true);
    buzz(HapticFeedback.selectionClick);
    widget.onStep();
    _n = 0;
    _wait = Timer(const Duration(milliseconds: 420), () {
      _repeat = Timer.periodic(const Duration(milliseconds: 110), (_) {
        _n++;
        (widget.onFast ?? (_) => widget.onStep())(_n);
      });
    });
  }

  void _stop() {
    _wait?.cancel();
    _repeat?.cancel();
    if (mounted && _down) setState(() => _down = false);
  }

  @override
  void dispose() {
    _wait?.cancel();
    _repeat?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Listener(
        onPointerDown: (_) => _start(),
        onPointerUp: (_) => _stop(),
        onPointerCancel: (_) => _stop(),
        child: AnimatedScale(
          scale: _down ? 0.92 : 1,
          duration: const Duration(milliseconds: 100),
          child: Container(
            width: widget.big ? 58 : 46,
            height: widget.big ? 54 : 40,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(15),
              color: Colors.white.withAlpha(_down ? 60 : 32),
              border: Border.all(color: Colors.white.withAlpha(46)),
            ),
            child: Icon(widget.icon, color: Colors.white, size: widget.big ? 26 : 22),
          ),
        ),
      );
}

/// M T W T F S S, and quick picks.
class _Days extends StatelessWidget {
  const _Days({required this.days, required this.onChanged});
  final Set<int> days;
  final ValueChanged<Set<int>> onChanged;

  @override
  Widget build(BuildContext context) {
    const letters = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
    bool same(Set<int> o) => o.length == days.length && o.containsAll(days);
    const weekdays = {1, 2, 3, 4, 5}, weekends = {6, 7};
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        for (var d = 1; d <= 7; d++) ...[
          if (d > 1) const SizedBox(width: 8),
          GestureDetector(
            onTap: () => onChanged(days.contains(d) ? ({...days}..remove(d)) : {...days, d}),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              width: 40,
              height: 40,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: days.contains(d) ? Colors.white : Colors.transparent,
                border: Border.all(color: days.contains(d) ? Colors.white : Colors.white.withAlpha(60)),
              ),
              child: Text(letters[d - 1], style: ts(14.5, weight: FontWeight.w700, color: days.contains(d) ? kInk : kSoft)),
            ),
          ),
        ],
      ]),
      const SizedBox(height: 12),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final (label, set) in const [('Every day', kEveryDay), ('Weekdays', weekdays), ('Weekends', weekends)])
          _Chip(label: label, picked: same(set), onTap: () => onChanged({...set})),
      ]),
      if (days.isEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Text('Pick at least one day.', style: ts(13.5, color: kUnlocked)),
        ),
    ]);
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.label, required this.picked, required this.onTap});
  final String label;
  final bool picked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            color: picked ? Colors.white.withAlpha(60) : Colors.transparent,
            border: Border.all(color: Colors.white.withAlpha(picked ? 140 : 60)),
          ),
          child: Text(label, style: ts(13.5, weight: FontWeight.w600, color: picked ? Colors.white : kSoft)),
        ),
      );
}
