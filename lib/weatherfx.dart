// Weather on the background, from Foyer TV: light rain, a downpour, a thunderstorm, snow,
// sleet or fog drawn over the scenery when that's the weather outside (Home Assistant's
// weather entity here; Foyer TV's idea came from couch-tv's ambient weather, MIT).
// Every particle's position is worked out from the time, so nothing is kept per frame and
// it stays light on the tablet.
import 'dart:math';
import 'package:flutter/material.dart';
import 'ha.dart';
import 'store.dart';

enum FxKind { none, rain, pour, storm, snow, sleet, fog }

/// What each one is called in Settings.
const kFxNames = {
  FxKind.rain: 'Rain',
  FxKind.pour: 'Downpour',
  FxKind.storm: 'Thunderstorm',
  FxKind.snow: 'Snow',
  FxKind.sleet: 'Sleet',
  FxKind.fog: 'Fog',
};

/// Settings → Panel → Try the weather: shows one on the clock until it's set back to Off.
final ValueNotifier<FxKind?> kWeatherPreview = ValueNotifier(null);

/// Home Assistant's weather condition -> effect.
FxKind fxFor(String? condition) => switch (condition) {
      'rainy' => FxKind.rain,
      'pouring' || 'hail' => FxKind.pour,
      'lightning-rainy' || 'lightning' => FxKind.storm,
      'snowy' => FxKind.snow,
      'snowy-rainy' => FxKind.sleet,
      'fog' => FxKind.fog,
      _ => FxKind.none,
    };

/// What to draw now: a preview, or the weather outside when it's turned on.
FxKind activeFx(Prefs p, HaClient ha) => kWeatherPreview.value ?? (p.weatherFx ? fxFor(ha.weather?.state) : FxKind.none);

class WeatherFx extends StatefulWidget {
  const WeatherFx({super.key, required this.kind});
  final FxKind kind;

  @override
  State<WeatherFx> createState() => _WeatherFxState();
}

class _WeatherFxState extends State<WeatherFx> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(seconds: 60));

  @override
  void initState() {
    super.initState();
    if (widget.kind != FxKind.none) _c.repeat();
  }

  @override
  void didUpdateWidget(WeatherFx old) {
    super.didUpdateWidget(old);
    if (widget.kind == FxKind.none) {
      _c.stop();
    } else if (!_c.isAnimating) {
      _c.repeat();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.kind == FxKind.none) return const SizedBox.shrink();
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(painter: _FxPainter(widget.kind, _c), size: Size.infinite),
      ),
    );
  }
}

class _FxPainter extends CustomPainter {
  _FxPainter(this.kind, this.anim) : super(repaint: anim);
  final FxKind kind;
  final Animation<double> anim;

  // fixed random numbers per particle, made once
  static final List<List<double>> _seeds = () {
    final r = Random(7);
    return List.generate(260, (_) => List.generate(5, (_) => r.nextDouble()));
  }();

  double get _t => anim.value * 60; // seconds into the minute

  @override
  void paint(Canvas canvas, Size size) {
    switch (kind) {
      case FxKind.rain:
        _rain(canvas, size, 150, 1.0);
      case FxKind.pour:
        _rain(canvas, size, 230, 1.3);
      case FxKind.storm:
        _rain(canvas, size, 220, 1.3);
        _flash(canvas, size);
      case FxKind.snow:
        _snow(canvas, size, 130, 0);
      case FxKind.sleet:
        _rain(canvas, size, 80, 0.9);
        _snow(canvas, size, 70, 120);
      case FxKind.fog:
        _fog(canvas, size);
      case FxKind.none:
        break;
    }
  }

  void _rain(Canvas canvas, Size size, int n, double hard) {
    final p = Paint()
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    const slant = 0.18; // drops lean a little with the wind
    for (var i = 0; i < n; i++) {
      final s = _seeds[i];
      final depth = 0.4 + s[2] * 0.6; // far drops are slower, thinner and fainter
      final speed = (900 + s[3] * 700) * depth * hard; // px per second
      final len = (28 + s[4] * 34) * depth * hard;
      final travel = size.height + len + 200;
      final y = (s[1] * travel + _t * speed) % travel - len - 100;
      final x = (s[0] * (size.width + 300) + y * slant) % (size.width + 300) - 150;
      p
        ..strokeWidth = 1.2 + depth * 1.4
        ..color = Color.fromRGBO(210, 225, 255, 0.10 + depth * 0.22);
      canvas.drawLine(Offset(x, y), Offset(x + len * slant, y + len), p);
    }
  }

  void _flash(Canvas canvas, Size size) {
    // a soft flash now and then (about every 17 seconds, two quick pulses)
    final t = _t % 17;
    double a = 0;
    if (t < 0.25) a = (0.25 - t) / 0.25 * 0.16;
    if (t > 0.45 && t < 0.8) a = (0.8 - t) / 0.35 * 0.10;
    if (a > 0) canvas.drawRect(Offset.zero & size, Paint()..color = Color.fromRGBO(220, 230, 255, a));
  }

  void _snow(Canvas canvas, Size size, int n, int from) {
    final p = Paint();
    for (var i = from; i < from + n; i++) {
      final s = _seeds[i];
      final depth = 0.35 + s[2] * 0.65;
      final speed = (40 + s[3] * 60) * depth; // gentle
      final r = 1.6 + depth * 4.2;
      final travel = size.height + 40;
      final y = (s[1] * travel + _t * speed) % travel - 20;
      final sway = sin(_t * (0.4 + s[4] * 0.6) + s[0] * 20) * 26 * depth;
      final x = (s[0] * size.width + sway + _t * 8 * depth) % size.width;
      p.color = Color.fromRGBO(255, 255, 255, 0.25 + depth * 0.5);
      canvas.drawCircle(Offset(x, y), r, p);
    }
  }

  void _fog(Canvas canvas, Size size) {
    // a few wide, soft bands of mist drifting slowly across the lower half
    for (var i = 0; i < 6; i++) {
      final s = _seeds[i];
      final w = size.width * (0.7 + s[0] * 0.6);
      final h = size.height * (0.16 + s[1] * 0.14);
      final dir = i.isEven ? 1 : -1;
      final cx = ((s[2] * (size.width + w)) + dir * _t * (6 + s[3] * 10)) % (size.width + w) - w / 2;
      final cy = size.height * (0.45 + s[4] * 0.45);
      final rect = Rect.fromCenter(center: Offset(cx, cy), width: w, height: h);
      final p = Paint()
        ..shader = RadialGradient(colors: [
          Color.fromRGBO(225, 230, 235, 0.16 + s[1] * 0.08),
          const Color.fromRGBO(225, 230, 235, 0),
        ]).createShader(rect);
      canvas.drawOval(rect, p);
    }
  }

  @override
  bool shouldRepaint(_FxPainter old) => old.kind != kind;
}
