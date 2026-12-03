// Foyer TV's photo scenes, with the big clock tucked *behind* the front of the scenery
// (the peaks overlap the bottom of the digits). Same photos and placements as Foyer TV;
// drawn on Foyer's 1920 x 1080 canvas and scaled to cover the tablet's screen.
import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'store.dart';

class PhotoScene {
  const PhotoScene(this.name, this.top, {this.frontTop});
  final String name;

  /// Where the top of the clock goes (on the 1920 x 1080 canvas).
  final double top;

  /// Where the cut-out strip (scenes/<key>-front.webp, 420 tall) goes; null = nothing in front.
  final double? frontTop;
}

const Map<String, PhotoScene> kPhotoScenes = {
  'meadow': PhotoScene('Misty meadow', 150, frontTop: 310),
  'matterhorn': PhotoScene('Matterhorn', 150),
  'volcano': PhotoScene('Volcano at dusk', 150, frontTop: 400),
  'starlake': PhotoScene('Starry lake', 150),
  'mistforest': PhotoScene('Misty forest', 150, frontTop: 130),
  // photos by Christian Joudrey, John Fowler and Jonny Gios on Unsplash
  'beach': PhotoScene('Palm beach', 150, frontTop: 280),
  'badlands': PhotoScene('Starry badlands', 150, frontTop: 300),
  'lakeland': PhotoScene('Mountain lake', 150, frontTop: 150),
};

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
  const SceneView({super.key, required this.which, required this.clock, required this.clock24, this.sun, this.below});
  final String which; // '' = what suits the time of day
  final bool clock;
  final bool clock24;
  final (DateTime, DateTime)? sun;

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
    final ft = sc.frontTop;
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
                child: _Clock(top: sc.top, now: _now, h24: widget.clock24),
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
              left: 0,
              right: 0,
              top: sc.top + 6 + 400 + 18, // just under the digits
              child: AnimatedOpacity(
                opacity: widget.clock ? 1 : 0,
                duration: const Duration(milliseconds: 500),
                child: Center(child: widget.below),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

/// The date and the big clock (Plus Jakarta Sans Bold, 400 px), as on Foyer TV.
class _Clock extends StatelessWidget {
  const _Clock({required this.top, required this.now, required this.h24});
  final double top;
  final DateTime now;
  final bool h24;

  @override
  Widget build(BuildContext context) => Stack(children: [
        Positioned(
          left: 0,
          right: 0,
          top: max(top - 95, 74),
          child: Text(longDate(now),
              textAlign: TextAlign.center,
              style: const TextStyle(
                  fontFamily: 'PlusJakartaSans',
                  fontSize: 44,
                  height: 1.0,
                  fontWeight: FontWeight.w500,
                  color: Color(0xEBFFFFFF),
                  shadows: [Shadow(color: Color(0x99000000), blurRadius: 18, offset: Offset(0, 2))])),
        ),
        Positioned(
          left: 0,
          right: 0,
          top: top + 6,
          child: Text(timeNow(now, h24),
              textAlign: TextAlign.center,
              style: const TextStyle(
                  fontFamily: 'PlusJakartaSans',
                  fontSize: 400,
                  height: 1.0,
                  fontWeight: FontWeight.w700,
                  color: Color(0xD7FFFFFF),
                  shadows: [Shadow(color: Color(0x46000000), blurRadius: 20, offset: Offset(0, 4))])),
        ),
      ]);
}
