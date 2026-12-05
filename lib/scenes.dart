// Foyer TV's photo scenes, with the big clock tucked *behind* the front of the scenery (iOS's
// depth effect): drawn on Foyer's 1920 x 1080 canvas and scaled to cover the tablet's screen.
// 1.4 placed the clock on each photo so the scenery only ever tucks a little into the bottom of the
// digits, kept it clear of the greeting and the forecast, and fitted it to a portrait screen.
import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'store.dart';

class PhotoScene {
  const PhotoScene(this.name, {this.baseline = 490, this.depth = kLowestClock, this.size = 400, this.frontTop});
  final String name;

  /// Where the bottom of the digits sits on the canvas: clear of the scenery, or (with a front)
  /// a few pixels behind its top, like iOS's depth effect.
  final double baseline;

  /// With a front: the lowest the digits may go and still show nearly all of every digit
  /// (when the top of the screen is busy and the clock moves down).
  final double depth;

  /// The clock's size on the canvas (Plus Jakarta Sans Bold), when the screen has room.
  final double size;

  /// Where the cut-out strip (scenes/<key>-front.webp, 420 tall) goes; null = nothing in front.
  final double? frontTop;
}

// The bright photos (meadow, matterhorn, misty forest, beach, lake) have their highlights pulled
// down behind the clock (tools/grade_scenes.py), so white digits read on them.
const Map<String, PhotoScene> kPhotoScenes = {
  'meadow': PhotoScene('Misty meadow', frontTop: 310),
  'matterhorn': PhotoScene('Matterhorn'),
  'volcano': PhotoScene('Volcano at dusk', baseline: 585, depth: 595, frontTop: 400), // the peak just into the digits
  'starlake': PhotoScene('Starry lake'),
  'mistforest': PhotoScene('Misty forest'),
  // photos by Christian Joudrey, John Fowler and Jonny Gios on Unsplash
  'beach': PhotoScene('Palm beach', frontTop: 280),
  'badlands': PhotoScene('Starry badlands', baseline: 455, depth: 460, frontTop: 300), // the hoodoo's top
  'lakeland': PhotoScene('Mountain lake', baseline: 480, depth: 490, frontTop: 150), // the peaks into the 0s
};

/// The lowest the digits ever go (the forecast and the Hilo note are under them).
const double kLowestClock = 600;

// Plus Jakarta Sans Bold, per point of size: the digits' height, and their bottom from the top of
// the line (height 1.0).
const double _kCap = 0.7725;
const double _kBottom = 0.912; // measured on the screenshots (Flutter puts the glyphs lower than the font tools do)

/// How much the date and its gap take above the digits, for a clock of [size].
double _dateRoom(double size) => 78 * _dateScale(size);
double _dateScale(double size) => (size / 400).clamp(0.7, 1.0).toDouble();
double _above(double size) => _kCap * size + _dateRoom(size);

/// The top of the date, for a clock of [size] with the bottom of its digits at [baseline].
double clockTop(double size, double baseline) => baseline - _above(size);

/// The biggest clock whose date and digits fit in [room] above the bottom of the digits.
double _fitSize(double room) {
  final s = room / (_kCap + 78 / 400);
  return max(120.0, s >= 280 ? s : (room - 78 * 0.7) / _kCap);
}

/// Where the clock goes for [sc]: as big as the scene wants but no wider than [maxSize] allows, and
/// with its date below [minTop] (the greeting, the Christmas lights). Shrunk for width, the digits
/// keep their top and rise away from the scenery; pushed down, they slide toward the scenery as far
/// as the depth effect stays light, and if the clock would get much smaller that way, the scenery
/// goes behind it instead.
({double size, double baseline, bool front}) placeClock(PhotoScene sc, {required double minTop, required double maxSize}) {
  final want = min(sc.size, maxSize);
  final hasFront = sc.frontTop != null;
  var baseline = sc.baseline - _kCap * (sc.size - want);
  if (baseline - _above(want) >= minTop) return (size: want, baseline: baseline, front: hasFront);
  if (hasFront) {
    baseline = min(min(max(sc.depth, sc.baseline), kLowestClock), minTop + _above(want));
    final size = baseline - _above(want) < minTop ? min(want, _fitSize(baseline - minTop)) : want;
    if (size >= 0.9 * want) return (size: size, baseline: baseline, front: true);
  }
  baseline = min(kLowestClock, minTop + _above(want));
  final size = baseline - _above(want) < minTop ? min(want, _fitSize(baseline - minTop)) : want;
  return (size: size, baseline: baseline, front: false);
}

/// The widest the time can be, per point of size (digits differ in width, so not the time now:
/// the clock shouldn't change size from one minute to the next).
double _widthPerPoint(bool h24) => (_widths[h24] ??= _measureWidest(h24));
final Map<bool, double> _widths = {};
double _measureWidest(bool h24) {
  double w(String t) {
    final tp = TextPainter(
        text: TextSpan(text: t, style: const TextStyle(fontFamily: 'PlusJakartaSans', fontSize: 100, height: 1.0, fontWeight: FontWeight.w700)),
        textDirection: TextDirection.ltr)
      ..layout();
    return tp.width / 100;
  }

  final digit = [for (var i = 0; i < 10; i++) w('$i')];
  double widest(Iterable<int> ds) => ds.map((d) => digit[d]).reduce(max);
  final colon = w(':');
  final minutes = widest([0, 1, 2, 3, 4, 5]) + widest(List.generate(10, (i) => i));
  final hours = h24 ? widest([0, 1, 2]) + widest(List.generate(10, (i) => i)) : max(digit[1] + widest([0, 1, 2]), widest(List.generate(9, (i) => i + 1)));
  return hours + colon + minutes;
}

const List<String> kSceneOrder = [
  'meadow', 'mistforest', 'matterhorn', 'lakeland', 'volcano', 'beach', 'starlake', 'badlands'
];

String _alt(DateTime d, String a, String b) => d.day.isEven ? a : b;

/// The scene that suits the time of day; uses Home Assistant's sunrise and sunset when known.
String sceneForNow((DateTime, DateTime)? sun) {
  final now = DateTime.now();
  final night = _alt(now, 'starlake', 'badlands');
  if (sun != null) {
    final (rise, set) = sun;
    if (now.isBefore(rise.subtract(const Duration(minutes: 45)))) return night;
    if (now.isBefore(rise.add(const Duration(minutes: 90)))) return 'meadow';
    if (now.isBefore(DateTime(now.year, now.month, now.day, 11))) return 'mistforest';
    if (now.isBefore(set.subtract(const Duration(minutes: 100)))) return _alt(now, 'matterhorn', 'lakeland');
    if (now.isBefore(set.add(const Duration(minutes: 40)))) return _alt(now, 'volcano', 'beach');
    return night;
  }
  final h = now.hour;
  if (h >= 5 && h < 8) return 'meadow';
  if (h >= 8 && h < 11) return 'mistforest';
  if (h >= 11 && h < 16) return _alt(now, 'matterhorn', 'lakeland');
  if (h >= 16 && h < 20) return _alt(now, 'volcano', 'beach');
  return night;
}

/// The scenery filling the screen. [clock] fades the big clock in and out.
class SceneView extends StatefulWidget {
  const SceneView(
      {super.key, required this.which, required this.clock, required this.clock24, this.sun, this.below, this.topClear = 0, this.sideClear = 0});
  final String which; // '' = what suits the time of day
  final bool clock;
  final bool clock24;
  final (DateTime, DateTime)? sun;

  /// On the screen (logical pixels): how far down the greeting and the pills (and at Christmas,
  /// the lights) reach, so the date starts below them; and how much of each side the forecast
  /// down the side takes, so the digits stay clear of it.
  final double topClear;
  final double sideClear;

  /// Shown directly under the big clock (on the 1920 x 1080 canvas, in front of the scenery),
  /// and fading with it: the forecast, when Settings puts it there.
  final Widget? below;
  @override
  State<SceneView> createState() => _SceneViewState();
}

class _SceneViewState extends State<SceneView> {
  Timer? _t;
  DateTime _now = DateTime.now();

  @override
  void initState() {
    super.initState();
    _tick();
  }

  void _tick() {
    _now = DateTime.now();
    if (mounted) setState(() {});
    _t = Timer(Duration(seconds: 61 - _now.second), _tick); // once a minute, on the minute
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final name = kPhotoScenes.containsKey(widget.which) ? widget.which : sceneForNow(widget.sun);
    final sc = kPhotoScenes[name]!;
    return LayoutBuilder(builder: (context, c) {
      // the part of the canvas the screen shows (cover: the sides are cut on a wide screen, much
      // more in portrait), and the clock placed to fit it
      final w = c.maxWidth, h = c.maxHeight;
      final s = max(w / 1920, h / 1080);
      final vw = w / s, vh = h / s;
      final side = max(widget.sideClear / s, 24.0);
      final place = placeClock(sc,
          minTop: (1080 - vh) / 2 + widget.topClear / s, maxSize: (vw - 2 * side - 40) / _widthPerPoint(widget.clock24));
      final ft = place.front ? sc.frontTop : null;
      final k = place.size / 400;
      final belowWidth = (vw - 2 * side) / k;
      return ClipRect(
        child: FittedBox(
          fit: BoxFit.cover,
          child: SizedBox(
            width: 1920,
            height: 1080,
            child: Stack(fit: StackFit.expand, children: [
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 1800),
                layoutBuilder: (cur, prev) => Stack(fit: StackFit.expand, children: [...prev, if (cur != null) cur]),
                child: Stack(key: ValueKey(name), fit: StackFit.expand, children: [
                  Image.asset('scenes/$name.jpg',
                      fit: BoxFit.cover,
                      gaplessPlayback: true,
                      errorBuilder: (_, __, ___) => const ColoredBox(color: Color(0xFF0B0F1E))),
                  AnimatedOpacity(
                    opacity: widget.clock ? 1 : 0,
                    duration: const Duration(milliseconds: 500),
                    child: RepaintBoundary(
                        child: _Clock(size: place.size, baseline: place.baseline, now: _now, h24: widget.clock24)),
                  ),
                  if (ft != null)
                    Positioned(
                      left: 0,
                      top: ft,
                      width: 1920,
                      height: 420,
                      child: Image.asset('scenes/$name-front.webp',
                          fit: BoxFit.fill, gaplessPlayback: true, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
                    ),
                ]),
              ),
              if (widget.below != null)
                Positioned(
                  left: 960 - belowWidth / 2,
                  width: belowWidth,
                  top: place.baseline + 30 * k, // just under the digits, and sized with them
                  child: Transform.scale(
                    scale: k,
                    alignment: Alignment.topCenter,
                    child: AnimatedOpacity(
                      opacity: widget.clock ? 1 : 0,
                      duration: const Duration(milliseconds: 500),
                      child: Center(child: FittedBox(fit: BoxFit.scaleDown, child: widget.below)),
                    ),
                  ),
                ),
            ]),
          ),
        ),
      );
    });
  }
}

/// The date and the big clock (Plus Jakarta Sans Bold, as on Foyer TV), with the bottom of the
/// digits at [baseline]. Nearly solid white, with a tight shadow for the edges and a wide soft
/// one that darkens the scenery just around the digits (iOS's legibility shadow), so it reads on
/// bright skies too.
class _Clock extends StatelessWidget {
  const _Clock({required this.size, required this.baseline, required this.now, required this.h24});
  final double size;
  final double baseline;
  final DateTime now;
  final bool h24;

  @override
  Widget build(BuildContext context) {
    final k = size / 400;
    final d = _dateScale(size);
    return Stack(children: [
      Positioned(
        left: 0,
        right: 0,
        top: baseline - _above(size),
        child: Text(longDate(now),
            textAlign: TextAlign.center,
            style: TextStyle(
                fontFamily: 'PlusJakartaSans',
                fontSize: 50 * d,
                height: 1.0,
                fontWeight: FontWeight.w600,
                color: const Color(0xF5FFFFFF),
                shadows: [Shadow(color: const Color(0x6E000000), blurRadius: 16 * d, offset: Offset(0, 2 * d))])),
      ),
      Positioned(
        left: 0,
        right: 0,
        top: baseline - _kBottom * size,
        child: Text(timeNow(now, h24),
            textAlign: TextAlign.center,
            style: TextStyle(
                fontFamily: 'PlusJakartaSans',
                fontSize: size,
                height: 1.0,
                fontWeight: FontWeight.w700,
                color: const Color(0xF5FFFFFF),
                shadows: [
                  Shadow(color: const Color(0x3C000000), blurRadius: 6 * k, offset: Offset(0, 2 * k)),
                  Shadow(color: const Color(0x50000000), blurRadius: 48 * k, offset: Offset(0, 8 * k)),
                ])),
      ),
    ]);
  }
}
