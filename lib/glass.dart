// Foyer's look: sheets of frosted glass over the scenery, soft white type, and a solid white
// pill for whatever is picked (the same as Foyer TV's settings and setup).
import 'dart:ui' as ui;
import 'package:flutter/material.dart';

const kFont = 'PlusJakartaSans';
const kInk = Color(0xFF111528); // dark text on a white pill
const kWarm = Color(0xFFFFC46B); // a light that's on
const kHeat = Color(0xFFFF8A5B); // a thermostat that's heating
const kPlug = Color(0xFF7EE2B8); // a plug that's on
const kCool = Color(0xFF8AB4FF); // locks, links
const kLocked = Color(0xFF4ADE80); // a lock that's locked
const kUnlocked = Color(0xFFFF5C5C); // a lock that's unlocked (or jammed)
const kSoft = Color(0xB3FFFFFF); // secondary white text
const kFaint = Color(0x80FFFFFF);

const kShadow = [Shadow(color: Color(0x80000000), blurRadius: 16, offset: Offset(0, 2))];

/// A sheet of glass. [blur] frosts what's behind it (costly, so only for things over the
/// sharp scenery; on the controls screen the scenery is already blurred).
class Glass extends StatelessWidget {
  const Glass({
    super.key,
    required this.child,
    this.radius = 26,
    this.padding = EdgeInsets.zero,
    this.blur = false,
    this.strength = 1.0,
    this.picked = false,
  });
  final Widget child;
  final double radius;
  final EdgeInsetsGeometry padding;
  final bool blur;
  final double strength;
  final bool picked;

  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(radius);
    final a = (0x38 * strength).round().clamp(0, 255), b = (0x14 * strength).round().clamp(0, 255);
    Widget body = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: r,
        color: picked ? Colors.white : null,
        gradient: picked
            ? null
            : LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Colors.white.withAlpha(a), Colors.white.withAlpha(b)],
              ),
        border: Border.all(color: picked ? Colors.white : const Color(0x33FFFFFF), width: 1),
      ),
      child: Padding(padding: padding, child: child),
    );
    if (blur) {
      body = BackdropFilter(filter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18), child: body);
    }
    return ClipRRect(borderRadius: r, child: body);
  }
}

/// Shrinks a little while pressed, like Foyer's tiles.
class Press extends StatefulWidget {
  const Press({super.key, required this.child, this.onTap, this.onLongPress, this.scale = 0.96});
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double scale;
  @override
  State<Press> createState() => _PressState();
}

class _PressState extends State<Press> {
  bool _down = false;

  void _set(bool v) {
    if (_down != v && mounted) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => _set(true),
        onTapUp: (_) => _set(false),
        onTapCancel: () => _set(false),
        onTap: widget.onTap,
        onLongPress: widget.onLongPress == null
            ? null
            : () {
                _set(false);
                widget.onLongPress!();
              },
        child: AnimatedScale(
          scale: _down ? widget.scale : 1,
          duration: const Duration(milliseconds: 120),
          curve: Curves.easeOut,
          child: widget.child,
        ),
      );
}

/// A rounded glass button with words (and an icon). Picked = solid white with dark words.
class Pill extends StatelessWidget {
  const Pill({
    super.key,
    required this.label,
    this.icon,
    this.iconColor,
    this.picked = false,
    this.onTap,
    this.onLongPress,
    this.blur = false,
    this.big = false,
  });
  final String label;
  final IconData? icon;
  final Color? iconColor;
  final bool picked;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final bool blur;
  final bool big;

  @override
  Widget build(BuildContext context) {
    final fg = picked ? kInk : Colors.white;
    return Press(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Glass(
        radius: 999,
        blur: blur,
        picked: picked,
        padding: EdgeInsets.symmetric(horizontal: big ? 26 : 20, vertical: big ? 15 : 11),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[
            Icon(icon, size: big ? 24 : 20, color: picked ? kInk : (iconColor ?? Colors.white)),
            const SizedBox(width: 9),
          ],
          Text(label,
              style: TextStyle(
                  fontFamily: kFont, fontSize: big ? 20 : 17, fontWeight: FontWeight.w600, color: fg, height: 1.1)),
        ]),
      ),
    );
  }
}

/// A round glass button with an icon (Foyer's search / settings / moon buttons).
class RoundButton extends StatelessWidget {
  const RoundButton({super.key, required this.icon, this.onTap, this.onLongPress, this.size = 60, this.picked = false});
  final IconData icon;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double size;
  final bool picked;

  @override
  Widget build(BuildContext context) => Press(
        onTap: onTap,
        onLongPress: onLongPress,
        child: SizedBox(
          width: size,
          height: size,
          child: Glass(
            radius: size / 2,
            blur: true,
            picked: picked,
            child: Center(child: Icon(icon, color: picked ? kInk : Colors.white, size: size * 0.45)),
          ),
        ),
      );
}

/// Foyer's dark blue-to-purple backdrop (setup and settings).
class NightBackdrop extends StatelessWidget {
  const NightBackdrop({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: const BoxDecoration(color: Color(0xFF080A16)),
        child: Stack(fit: StackFit.expand, children: [
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: Alignment(-0.55, -0.35),
                radius: 1.1,
                colors: [Color(0xFF22306E), Color(0x0022306E)],
              ),
            ),
          ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: Alignment(0.65, 0.25),
                radius: 0.9,
                colors: [Color(0xCC4A2477), Color(0x004A2477)],
              ),
            ),
          ),
          child,
        ]),
      );
}

/// The app's mark: Foyer's blue-purple tile with a little house.
class AppMark extends StatelessWidget {
  const AppMark({super.key, this.size = 150});
  final double size;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(size * 0.26),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF4F7BF7), Color(0xFF8B3FC4)],
          ),
          boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 30, offset: Offset(0, 10))],
        ),
        child: Icon(Icons.cottage_rounded, size: size * 0.52, color: const Color(0xFFFFEBD2)),
      );
}

TextStyle ts(double size,
        {FontWeight weight = FontWeight.w500, Color color = Colors.white, double? height, List<Shadow>? shadows, double? letterSpacing}) =>
    TextStyle(
        fontFamily: kFont, fontSize: size, fontWeight: weight, color: color, height: height, shadows: shadows, letterSpacing: letterSpacing);
