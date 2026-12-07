// The tiles inside a room card: lights (tap = on/off, slide = brightness), thermostats
// (− / +), plugs and locks. Hold any tile for its panel: controls (colour, rename, hide) and
// its schedules. A ⚡ beside the name means an automation runs it.
import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'glass.dart';
import 'ha.dart';
import 'panel.dart';
import 'pin.dart';
import 'store.dart';

String deg(double t) => t % 1 == 0 ? t.toStringAsFixed(0) : t.toStringAsFixed(1);

const double kLightH = 120, kClimateH = 136, kSmallH = 80, kGap = 10, kMinTile = 150;

/// How many small tiles fit across a room card this wide (at least two).
int perRowFor(double w) => max(2, ((w + kGap) / (kMinTile + kGap)).floor());

/// How many places a thermostat takes: two, or the whole row when two thermostats wouldn't
/// fit side by side (so they stack neatly instead of leaving a gap).
int climateSlots(List<Item> items, int perRow) {
  if (perRow < 4 && items.where((i) => i.kind == Kind.climate).length > 1) return perRow;
  return min(2, perRow);
}

/// How tall a room's tiles are, [perRow] small tiles to a row.
double tilesHeight(List<Item> items, int perRow) {
  var h = 0.0, rowH = 0.0;
  var used = 0;
  final cs = climateSlots(items, perRow);
  for (final i in items) {
    final slots = i.kind == Kind.climate ? cs : 1;
    final th = switch (i.kind) { Kind.climate => kClimateH, Kind.light => kLightH, _ => kSmallH };
    if (used + slots > perRow) {
      h += rowH + kGap;
      rowH = 0;
      used = 0;
    }
    used += slots;
    if (th > rowH) rowH = th;
  }
  if (used > 0) h += rowH;
  return h;
}

/// The tiles of one room: as many small tiles to a row as fit (a thermostat takes two places,
/// and a room with just one thing gets one wide tile).
class RoomTiles extends StatelessWidget {
  const RoomTiles({super.key, required this.items, required this.ha, required this.room});
  final List<Item> items;
  final HaClient ha;
  final String room;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final w = c.maxWidth;
        final perRow = perRowFor(w);
        final unit = (w - kGap * (perRow - 1)) / perRow;
        final cs = climateSlots(items, perRow);
        double width(Kind k) {
          if (items.length == 1) return w;
          final slots = k == Kind.climate ? cs : 1;
          return unit * slots + kGap * (slots - 1);
        }

        return Wrap(spacing: kGap, runSpacing: kGap, children: [
          for (final i in items)
            SizedBox(
              width: width(i.kind),
              child: switch (i.kind) {
                Kind.light => LightTile(item: i, ha: ha, room: room),
                Kind.climate => ClimateTile(item: i, ha: ha, room: room),
                Kind.plug => PlugTile(item: i, ha: ha, room: room),
                Kind.lock => LockTile(item: i, ha: ha, room: room),
              },
            ),
        ]);
      });
}

/// A tile's name, with a ⚡ beside it when an automation runs it.
class TileName extends StatelessWidget {
  const TileName(this.text, {super.key, required this.size, this.bolt = false});
  final String text;
  final double size;
  final bool bolt;

  @override
  Widget build(BuildContext context) => Row(children: [
        Flexible(child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(size, weight: FontWeight.w600))),
        if (bolt)
          Padding(
            padding: const EdgeInsets.only(left: 3),
            child: Icon(Icons.bolt, size: size + 1, color: kWarm, semanticLabel: 'Has automations'),
          ),
      ]);
}

BoxDecoration _tileBox(bool lit) => BoxDecoration(
      borderRadius: BorderRadius.circular(22),
      color: Colors.white.withAlpha(lit ? 34 : 20),
      border: Border.all(color: Colors.white.withAlpha(lit ? 60 : 30)),
    );

class _Dot extends StatelessWidget {
  const _Dot({required this.icon, required this.on, required this.color, this.size = 40});
  final IconData icon;
  final bool on;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        width: size,
        height: size,
        decoration: BoxDecoration(shape: BoxShape.circle, color: on ? color : Colors.white.withAlpha(26)),
        child: Icon(icon, size: size * 0.52, color: on ? kInk : kSoft),
      );
}

Color? _rgb(Ent e) {
  final c = e.rgb;
  if (c == null) return null;
  return Color.fromARGB(255, c[0], c[1], c[2]);
}

// ------------------------------------------------------------------ lights

class LightTile extends StatefulWidget {
  const LightTile({super.key, required this.item, required this.ha, required this.room, this.inPanel = false});
  final Item item;
  final HaClient ha;
  final String room;
  final bool inPanel; // inside the item panel: no holding, no ⚡
  @override
  State<LightTile> createState() => _LightTileState();
}

class _LightTileState extends State<LightTile> {
  double? _drag; // 0-1 while sliding a finger across the tile

  @override
  Widget build(BuildContext context) {
    final e = widget.item.ent;
    final dead = e.unavailable;
    final color = _rgb(e) ?? kWarm;
    final pct = _drag != null ? (_drag! * 100).round() : e.brightnessPct;
    final lit = _drag != null ? pct > 0 : e.on;
    final dim = e.dimmable && !dead;
    return Opacity(
      opacity: dead ? 0.45 : 1,
      child: LayoutBuilder(builder: (context, c) {
        final w = c.maxWidth;
        double at(Offset p) => (p.dx / w).clamp(0.0, 1.0).toDouble();
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: dead ? null : () => widget.ha.toggle(e),
          onLongPress: widget.inPanel ? null : () => showItemPanel(context, item: widget.item, ha: widget.ha, room: widget.room),
          onHorizontalDragStart: dim ? (d) => setState(() => _drag = at(d.localPosition)) : null,
          onHorizontalDragUpdate: dim ? (d) => setState(() => _drag = at(d.localPosition)) : null,
          onHorizontalDragEnd: dim
              ? (_) {
                  final p = ((_drag ?? 0) * 100).round();
                  setState(() => _drag = null);
                  widget.ha.setBrightness(e, p < 3 ? 0 : p);
                }
              : null,
          onHorizontalDragCancel: dim ? () => setState(() => _drag = null) : null,
          child: Container(
            height: kLightH,
            decoration: _tileBox(lit),
            clipBehavior: Clip.antiAlias,
            child: Stack(children: [
              // the brightness, filling the tile from the left
              if (lit)
                AnimatedPositioned(
                  duration: Duration(milliseconds: _drag != null ? 0 : 220),
                  left: 0,
                  top: 0,
                  bottom: 0,
                  width: w * (dim ? pct / 100 : 1),
                  child: ColoredBox(color: color.withAlpha(dim ? 64 : 40)),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  _Dot(icon: lit ? Icons.lightbulb : Icons.lightbulb_outline, on: lit, color: color),
                  const Spacer(),
                  TileName(widget.item.name, size: 16, bolt: !widget.inPanel && widget.ha.hasAutomations(e.id)),
                  Text(dead ? 'Unavailable' : (lit ? (dim ? '$pct%' : 'On') : 'Off'), style: ts(14, color: kSoft)),
                ]),
              ),
            ]),
          ),
        );
      }),
    );
  }
}

// ------------------------------------------------------------------ thermostats

class ClimateTile extends StatefulWidget {
  const ClimateTile({super.key, required this.item, required this.ha, required this.room, this.inPanel = false});
  final Item item;
  final HaClient ha;
  final String room;
  final bool inPanel; // inside the item panel: no holding, no ⚡
  @override
  State<ClimateTile> createState() => _ClimateTileState();
}

class _ClimateTileState extends State<ClimateTile> {
  double? _want; // what you've tapped to, before it's sent
  Timer? _send;

  @override
  void dispose() {
    // a change still waiting to go out (the panel went back to the clock) is sent now,
    // quietly: no redraw while this tile is being taken down
    if ((_send?.isActive ?? false) && _want != null) {
      final e = widget.item.ent;
      e.attrs['temperature'] = _want;
      widget.ha.action('climate', 'set_temperature', entity: e.id, data: {'temperature': _want});
    }
    _send?.cancel();
    super.dispose();
  }

  void _step(int dir) {
    final e = widget.item.ent;
    final st = e.step <= 0 ? 0.5 : e.step;
    final base = _want ?? e.target ?? e.current ?? 20;
    var v = ((base + dir * st) / st).round() * st;
    v = v.clamp(e.minT, e.maxT).toDouble();
    setState(() => _want = v);
    _send?.cancel();
    // wait until the taps stop, then send once
    _send = Timer(const Duration(milliseconds: 900), () {
      widget.ha.setTemp(e, v);
      if (mounted) setState(() => _want = null);
    });
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.item.ent;
    final dead = e.unavailable;
    final now = e.current;
    final target = _want ?? e.target;
    final heat = !dead && e.heating;
    final sub = dead
        ? 'Unavailable'
        : [
            if (now != null) '${deg(now)}° now',
            if (heat) 'Heating' else if (e.state == 'off') 'Off',
          ].join(' · ');
    return Opacity(
      opacity: dead ? 0.45 : 1,
      child: GestureDetector(
        onLongPress: widget.inPanel ? null : () => showItemPanel(context, item: widget.item, ha: widget.ha, room: widget.room),
        child: Container(
          height: kClimateH,
          decoration: _tileBox(heat),
          padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
          child: Column(children: [
            Row(children: [
              _Dot(icon: Icons.local_fire_department_outlined, on: heat, color: kHeat),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  TileName(widget.item.name, size: 16, bolt: !widget.inPanel && widget.ha.hasAutomations(e.id)),
                  Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14, color: heat ? kHeat : kSoft)),
                ]),
              ),
            ]),
            const Spacer(),
            Row(children: [
              _StepButton(icon: Icons.remove_rounded, onTap: dead ? null : () => _step(-1)),
              Expanded(
                child: Text(target == null ? '—' : '${deg(target)}°',
                    textAlign: TextAlign.center, style: ts(26, weight: FontWeight.w700, height: 1.0)),
              ),
              _StepButton(icon: Icons.add_rounded, onTap: dead ? null : () => _step(1)),
            ]),
          ]),
        ),
      ),
    );
  }
}

class _StepButton extends StatelessWidget {
  const _StepButton({required this.icon, this.onTap});
  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Press(
        onTap: onTap,
        scale: 0.9,
        child: Container(
          width: 64,
          height: 44,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            color: Colors.white.withAlpha(30),
            border: Border.all(color: Colors.white.withAlpha(40)),
          ),
          child: Icon(icon, color: Colors.white, size: 26),
        ),
      );
}

// ------------------------------------------------------------------ plugs and locks

IconData plugIcon(String name) {
  final n = name.toLowerCase();
  if (n.contains('tree')) return Icons.park_outlined;
  if (n.contains('village')) return Icons.holiday_village_outlined;
  if (n.contains('fireplace')) return Icons.fireplace_outlined;
  if (n.contains('piano')) return Icons.piano;
  if (n.contains('fan')) return Icons.air;
  if (n.contains('tv')) return Icons.tv;
  if (n.contains('lamp') || n.contains('light')) return Icons.lightbulb_outline;
  return Icons.power_outlined;
}

class _SmallTile extends StatelessWidget {
  const _SmallTile({
    required this.icon,
    required this.on,
    required this.color,
    required this.name,
    required this.state,
    required this.dead,
    this.onTap,
    this.onLongPress,
    this.bolt = false,
  });
  final IconData icon;
  final bool on;
  final Color color;
  final String name;
  final String state;
  final bool dead;
  final bool bolt;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) => Opacity(
        opacity: dead ? 0.45 : 1,
        child: Press(
          onTap: dead ? null : onTap,
          onLongPress: onLongPress,
          child: Container(
            height: kSmallH,
            decoration: _tileBox(on),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(children: [
              _Dot(icon: icon, on: on, color: color, size: 38),
              const SizedBox(width: 10),
              Expanded(
                child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  TileName(name, size: 15, bolt: bolt),
                  Text(dead ? 'Unavailable' : state, style: ts(13, color: kSoft)),
                ]),
              ),
            ]),
          ),
        ),
      );
}

class PlugTile extends StatelessWidget {
  const PlugTile({super.key, required this.item, required this.ha, required this.room});
  final Item item;
  final HaClient ha;
  final String room;

  @override
  Widget build(BuildContext context) {
    final e = item.ent;
    return _SmallTile(
      icon: plugIcon(item.name),
      on: e.on,
      color: kPlug,
      name: item.name,
      state: e.on ? 'On' : 'Off',
      dead: e.unavailable,
      onTap: () => ha.toggle(e),
      onLongPress: () => showItemPanel(context, item: item, ha: ha, room: room),
      bolt: ha.hasAutomations(e.id),
    );
  }
}

class LockTile extends StatelessWidget {
  const LockTile({super.key, required this.item, required this.ha, required this.room});
  final Item item;
  final HaClient ha;
  final String room;

  @override
  Widget build(BuildContext context) {
    final e = item.ent;
    final locked = e.locked;
    final busy = e.state == 'locking' || e.state == 'unlocking';
    return _SmallTile(
      icon: locked ? Icons.lock_outline : Icons.lock_open_outlined,
      on: !locked,
      color: kCool,
      name: item.name,
      state: busy ? (e.state == 'locking' ? 'Locking…' : 'Unlocking…') : (locked ? 'Locked' : 'Unlocked'),
      dead: e.unavailable,
      onTap: () async {
        final ok = await confirmLock(context, ha.prefs, item.name, lock: !locked);
        if (ok) ha.setLock(e, !locked);
      },
      onLongPress: () => showItemPanel(context, item: item, ha: ha, room: room),
      bolt: ha.hasAutomations(e.id),
    );
  }
}

// ------------------------------------------------------------------ dialogs

/// A glass card in the middle of the screen, over the blurred panel.
Future<T?> glassDialog<T>(BuildContext context, Widget Function(BuildContext) body, {double width = 560}) =>
    showGeneralDialog<T>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Close',
      barrierColor: const Color(0x66000000),
      transitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (ctx, _, __) => BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 10, sigmaY: 10),
        // with the keyboard up, the dialog sits in the space above it, so what's typed shows
        child: Builder(builder: (ctx) {
          final keyboard = MediaQuery.viewInsetsOf(ctx).bottom;
          return AnimatedPadding(
            padding: EdgeInsets.only(bottom: keyboard),
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
            child: Center(
              child: Material(
                type: MaterialType.transparency,
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: width),
                  child: Padding(
                    padding: EdgeInsets.all(keyboard > 0 ? 10 : 24),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(30),
                        color: const Color(0xE6161A2C),
                        border: Border.all(color: const Color(0x33FFFFFF)),
                      ),
                      child: Padding(padding: EdgeInsets.all(keyboard > 0 ? 20 : 26), child: body(ctx)),
                    ),
                  ),
                ),
              ),
            ),
          );
        }),
      ),
      transitionBuilder: (ctx, a, _, child) => FadeTransition(
        opacity: a,
        child: ScaleTransition(scale: Tween(begin: 0.96, end: 1.0).animate(a), child: child),
      ),
    );

Future<bool> confirm(BuildContext context, String question, String yes) async {
  final r = await glassDialog<bool>(
    context,
    (ctx) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(question, style: ts(24, weight: FontWeight.w700)),
      const SizedBox(height: 22),
      Row(mainAxisAlignment: MainAxisAlignment.end, children: [
        Pill(label: 'Cancel', onTap: () => Navigator.pop(ctx, false)),
        const SizedBox(width: 12),
        Pill(label: yes, picked: true, onTap: () => Navigator.pop(ctx, true)),
      ]),
    ]),
    width: 520,
  );
  return r == true;
}

Future<String?> askText(BuildContext context, String title, String initial, {String hint = ''}) {
  final ctl = TextEditingController(text: initial);
  return glassDialog<String>(
    context,
    (ctx) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(title, style: ts(24, weight: FontWeight.w700)),
      const SizedBox(height: 18),
      GlassField(controller: ctl, hint: hint, autofocus: true, onSubmitted: (v) => Navigator.pop(ctx, v)),
      const SizedBox(height: 20),
      Row(mainAxisAlignment: MainAxisAlignment.end, children: [
        Pill(label: 'Cancel', onTap: () => Navigator.pop(ctx)),
        const SizedBox(width: 12),
        Pill(label: 'Save', picked: true, onTap: () => Navigator.pop(ctx, ctl.text)),
      ]),
    ]),
  );
}

/// Scans the QR code Home Assistant shows for a new access token: asks which camera when the
/// tablet has both, then opens the scanner. The QR's text, or an error to show (both null when
/// cancelled).
Future<({String? text, String? error})> scanTokenQr(BuildContext context) async {
  const cantScan = "This tablet can't scan QR codes. Paste the token instead.";
  final (front, back) = await cameras();
  if (!front && !back) return (text: null, error: cantScan);
  bool? useFront = front != back ? front : null;
  if (useFront == null) {
    if (!context.mounted) return (text: null, error: null);
    useFront = await glassDialog<bool>(
      context,
      (ctx) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Scan the QR code', style: ts(26, weight: FontWeight.w700)),
        const SizedBox(height: 8),
        Text('In Home Assistant, create the token and have it show the QR code. Then:',
            style: ts(17, color: kSoft, height: 1.4)),
        const SizedBox(height: 20),
        _CameraChoice(
          icon: Icons.camera_rear,
          title: 'Back camera',
          text: 'Point the tablet at the QR code',
          onTap: () => Navigator.pop(ctx, false),
        ),
        const SizedBox(height: 12),
        _CameraChoice(
          icon: Icons.camera_front,
          title: 'Front camera',
          text: 'Hold the QR code up to the tablet (once it\'s on the wall)',
          onTap: () => Navigator.pop(ctx, true),
        ),
        const SizedBox(height: 20),
        Align(alignment: Alignment.centerRight, child: Pill(label: 'Cancel', onTap: () => Navigator.pop(ctx))),
      ]),
      width: 600,
    );
    if (useFront == null) return (text: null, error: null);
  }
  try {
    return (text: await scanQr(front: useFront), error: null);
  } on PlatformException catch (e) {
    return (
      text: null,
      error: switch (e.code) {
        'noPermission' => 'Foyer Home needs the camera to scan. Allow it when Android asks, or paste the token instead.',
        'busy' => null,
        _ => cantScan,
      }
    );
  } catch (_) {
    return (text: null, error: cantScan);
  }
}

class _CameraChoice extends StatelessWidget {
  const _CameraChoice({required this.icon, required this.title, required this.text, required this.onTap});
  final IconData icon;
  final String title;
  final String text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Press(
        onTap: onTap,
        child: Glass(
          radius: 22,
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
          child: Row(children: [
            Icon(icon, size: 30, color: Colors.white),
            const SizedBox(width: 16),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: ts(19, weight: FontWeight.w700)),
                const SizedBox(height: 3),
                Text(text, style: ts(15, color: kSoft, height: 1.3)),
              ]),
            ),
            const Icon(Icons.chevron_right, color: kSoft),
          ]),
        ),
      );
}

/// A text box in the glass style.
class GlassField extends StatelessWidget {
  const GlassField({
    super.key,
    required this.controller,
    this.hint = '',
    this.obscure = false,
    this.autofocus = false,
    this.onSubmitted,
    this.keyboard,
  });
  final TextEditingController controller;
  final String hint;
  final bool obscure;
  final bool autofocus;
  final ValueChanged<String>? onSubmitted;
  final TextInputType? keyboard;

  @override
  Widget build(BuildContext context) => TextField(
        controller: controller,
        obscureText: obscure,
        autofocus: autofocus,
        autocorrect: false,
        enableSuggestions: false,
        keyboardType: keyboard,
        onSubmitted: onSubmitted,
        cursorColor: Colors.white,
        style: ts(19),
        decoration: InputDecoration(
          hintText: hint,
          hintStyle: ts(19, color: kFaint),
          filled: true,
          fillColor: Colors.white.withAlpha(22),
          contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(18),
            borderSide: const BorderSide(color: Color(0x33FFFFFF)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(18),
            borderSide: const BorderSide(color: Colors.white, width: 1.5),
          ),
        ),
      );
}

const List<(String, List<int>?)> _swatches = [
  ('Warm white', null),
  ('Red', [255, 64, 48]),
  ('Orange', [255, 140, 40]),
  ('Yellow', [255, 214, 70]),
  ('Green', [70, 220, 110]),
  ('Teal', [40, 210, 200]),
  ('Blue', [60, 110, 255]),
  ('Purple', [150, 80, 255]),
  ('Pink', [255, 90, 190]),
];

/// The Controls tab of a tile's panel: switch it, brightness and colour for lights, the
/// temperature, lock or unlock; and rename or hide the tile.
class TileControls extends StatelessWidget {
  const TileControls({super.key, required this.item, required this.ha, required this.onHidden});
  final Item item;
  final HaClient ha;
  final VoidCallback onHidden;

  @override
  Widget build(BuildContext context) {
    final e = ha.states[item.ent.id] ?? item.ent;
    final light = item.kind == Kind.light;
    final name = ha.prefs.names[e.id] ?? item.name;
    final dead = e.unavailable;
    Widget label(String t) => Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(t, style: ts(15, color: kSoft)));
    return ListView(padding: EdgeInsets.zero, children: [
      if (!dead)
        switch (item.kind) {
          Kind.light || Kind.plug => Seg<bool>(
              options: const [(true, 'On', null), (false, 'Off', null)],
              value: e.on,
              onChanged: (v) {
                if (v != e.on) ha.toggle(e);
              },
            ),
          Kind.climate => ClimateTile(item: item, ha: ha, room: '', inPanel: true),
          Kind.lock => Seg<bool>(
              options: const [(true, 'Locked', Icons.lock_rounded), (false, 'Unlocked', Icons.lock_open_rounded)],
              value: e.locked,
              onChanged: (v) async {
                if (v == e.locked) return;
                final ok = await confirmLock(context, ha.prefs, name, lock: v);
                if (ok) ha.setLock(e, v);
              },
            ),
        },
      if (light && e.dimmable && !dead) ...[
        const SizedBox(height: 22),
        label('Brightness'),
        _BrightnessSlider(ent: e, ha: ha),
      ],
      if (light && e.hasColor && !dead) ...[
        const SizedBox(height: 14),
        label('Colour'),
        const SizedBox(height: 2),
        Wrap(spacing: 12, runSpacing: 12, children: [
          for (final (word, rgb) in _swatches)
            Press(
              onTap: () => rgb == null ? ha.setWarm(e) : ha.setColor(e, rgb),
              child: Tooltip(
                message: word,
                child: Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: rgb == null ? kWarm : Color.fromARGB(255, rgb[0], rgb[1], rgb[2]),
                    border: Border.all(color: Colors.white.withAlpha(140), width: 2),
                  ),
                ),
              ),
            ),
        ]),
      ],
      const SizedBox(height: 26),
      Wrap(spacing: 12, runSpacing: 12, children: [
        Pill(
          label: 'Rename',
          icon: Icons.edit_outlined,
          onTap: () async {
            final v = await askText(context, 'Name on the panel', name, hint: item.name);
            if (v == null) return;
            await ha.prefs.save((p) {
              if (v.trim().isEmpty) {
                p.names.remove(e.id);
              } else {
                p.names[e.id] = v.trim();
              }
            });
          },
        ),
        Pill(
          label: 'Hide from panel',
          icon: Icons.visibility_off_outlined,
          onTap: () async {
            final ok = await confirm(context, 'Hide $name?', 'Hide');
            if (!ok) return;
            await ha.prefs.save((p) {
              p.hidden.add(e.id);
              p.shown.remove(e.id);
            });
            onHidden();
          },
        ),
      ]),
      const SizedBox(height: 18),
      Text(e.id, style: ts(12.5, color: kFaint)),
    ]);
  }
}

class _BrightnessSlider extends StatefulWidget {
  const _BrightnessSlider({required this.ent, required this.ha});
  final Ent ent;
  final HaClient ha;
  @override
  State<_BrightnessSlider> createState() => _BrightnessSliderState();
}

class _BrightnessSliderState extends State<_BrightnessSlider> {
  double? _v;

  @override
  Widget build(BuildContext context) {
    final v = _v ?? widget.ent.brightnessPct.toDouble();
    return SliderTheme(
      data: SliderTheme.of(context).copyWith(
        trackHeight: 14,
        activeTrackColor: kWarm,
        inactiveTrackColor: Colors.white.withAlpha(40),
        thumbColor: Colors.white,
        overlayColor: Colors.white.withAlpha(30),
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 13),
      ),
      child: Slider(
        value: v.clamp(0, 100).toDouble(),
        min: 0,
        max: 100,
        onChanged: (x) => setState(() => _v = x),
        onChangeEnd: (x) {
          widget.ha.setBrightness(widget.ent, x.round());
          setState(() => _v = null);
        },
      ),
    );
  }
}
