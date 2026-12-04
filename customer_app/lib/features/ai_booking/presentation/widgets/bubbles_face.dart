import 'dart:math' as math;
import 'package:flutter/material.dart';

/// The moods Bubbles can show. The floating bubble uses [looking]; the chat
/// sheet can switch to [listening] (mic on), [thinking] (parsing) or [talking]
/// (replying) later.
enum BubblesMode { idle, looking, listening, thinking, talking }

/// Bubbles — the 💧 droplet assistant character: a light, bubbly water drop
/// (pointed top, round belly) with a face that blinks, glances around and
/// gently jiggles as it floats. Pure Flutter, no assets.
class BubblesFace extends StatefulWidget {
  final double size;
  final BubblesMode mode;
  const BubblesFace({
    super.key,
    this.size = 58,
    this.mode = BubblesMode.looking,
  });

  @override
  State<BubblesFace> createState() => _BubblesFaceState();
}

class _BubblesFaceState extends State<BubblesFace>
    with TickerProviderStateMixin {
  // Bob + jiggle + pupil glance.
  late final AnimationController _move = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3800),
  )..repeat();
  // Blink timing (independent so it feels natural).
  late final AnimationController _blink = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 4200),
  )..repeat();
  // Mouth talking bursts.
  late final AnimationController _talk = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 480),
  )..repeat();

  @override
  void dispose() {
    _move.dispose();
    _blink.dispose();
    _talk.dispose();
    super.dispose();
  }

  bool get _reduceMotion =>
      MediaQuery.maybeOf(context)?.disableAnimations ?? false;

  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    return AnimatedBuilder(
      animation: Listenable.merge([_move, _blink, _talk]),
      builder: (context, _) {
        final t = _reduceMotion ? 0.0 : _move.value;
        // Float up/down.
        final bob = -4.0 * (0.5 - 0.5 * math.cos(2 * math.pi * t));
        // Liquid squash/stretch.
        final wob = math.sin(2 * math.pi * t);
        final sx = 1 + 0.035 * wob;
        final sy = 1 - 0.035 * wob;

        return Transform.translate(
          offset: Offset(0, bob),
          child: Transform.scale(
            scaleX: sx,
            scaleY: sy,
            child: SizedBox(
              width: s,
              height: s,
              child: Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.center,
                children: [
                  // Body (teardrop + highlight + caustic + cheeks).
                  Positioned.fill(child: CustomPaint(painter: _DropPainter())),
                  // Face.
                  ..._eyes(s),
                  _mouth(s),
                  if (widget.mode == BubblesMode.listening) _ring(s),
                  if (widget.mode == BubblesMode.thinking) ..._thinkDots(s),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  // ── eyes ─────────────────────────────────────────────────────────────────
  List<Widget> _eyes(double s) {
    // Belly centre ~62% down; eyes sit in the belly.
    final eyeY = s * 0.56;
    final dx = s * 0.155; // spread from centre
    final eyeW = s * 0.135;
    final eyeH = s * 0.15;

    // Blink (quick dip near the middle of the loop). Idle blinks slower.
    double blinkScale() {
      if (widget.mode == BubblesMode.listening) return 1.25; // wide, no blink
      final b = _reduceMotion ? 0.0 : _blink.value;
      final d = (b - 0.5).abs();
      if (d < 0.03) return (d / 0.03).clamp(0.10, 1.0);
      return 1.0;
    }

    // Pupil glance (looking) / up (thinking) / centred (idle/listening).
    Offset pupil() {
      switch (widget.mode) {
        case BubblesMode.thinking:
          return Offset(0, -eyeH * 0.28);
        case BubblesMode.idle:
        case BubblesMode.listening:
          return Offset.zero;
        default:
          final t = _reduceMotion ? 0.0 : _move.value;
          double gx;
          if (t < 0.28) {
            gx = 0;
          } else if (t < 0.46) {
            gx = -1;
          } else if (t < 0.60) {
            gx = 0;
          } else if (t < 0.80) {
            gx = 1;
          } else {
            gx = 0;
          }
          return Offset(gx * eyeW * 0.28, 0);
      }
    }

    final sc = blinkScale();
    final p = pupil();

    Widget eye(double cx) => Positioned(
      left: cx - eyeW / 2,
      top: eyeY - eyeH / 2,
      width: eyeW,
      height: eyeH,
      child: Transform.scale(
        scaleY: sc,
        child: Container(
          decoration: const BoxDecoration(
            color: Color(0xFF0B2B6B),
            borderRadius: BorderRadius.all(Radius.elliptical(6, 7)),
          ),
          child: Center(
            child: Transform.translate(
              offset: p,
              child: Container(
                width: eyeW * 0.42,
                height: eyeW * 0.42,
                decoration: const BoxDecoration(
                  color: Color(0xFFEAF1FF),
                  shape: BoxShape.circle,
                ),
              ),
            ),
          ),
        ),
      ),
    );

    return [eye(s / 2 - dx), eye(s / 2 + dx)];
  }

  // ── mouth ────────────────────────────────────────────────────────────────
  Widget _mouth(double s) {
    final y = s * 0.72;
    double w = s * 0.16, h = s * 0.055;
    BorderRadius radius = const BorderRadius.vertical(
      bottom: Radius.circular(10),
    );

    if (widget.mode == BubblesMode.listening) {
      w = s * 0.11;
      h = s * 0.11;
      radius = BorderRadius.circular(20);
    } else if (widget.mode == BubblesMode.talking) {
      final o = _reduceMotion ? 0.0 : _talk.value;
      h = s * (0.04 + 0.09 * (0.5 - 0.5 * math.cos(2 * math.pi * o)));
      radius = BorderRadius.circular(20);
    }

    return Positioned(
      top: y - h / 2,
      child: Container(
        width: w,
        height: h,
        decoration: BoxDecoration(
          color: const Color(0xFF0B2B6B),
          borderRadius: radius,
        ),
      ),
    );
  }

  // ── listening ring ─────────────────────────────────────────────────────────
  Widget _ring(double s) {
    final v = _reduceMotion ? 0.5 : (_move.value % 1.0);
    return IgnorePointer(
      child: Opacity(
        opacity: (1 - v).clamp(0.0, 1.0) * 0.6,
        child: Transform.scale(
          scale: 0.9 + v * 0.5,
          child: Container(
            width: s,
            height: s,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: const Color(0xFF7CA9FF), width: 2),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _thinkDots(double s) {
    return [
      Positioned(
        top: -s * 0.10,
        right: s * 0.06,
        child: Row(
          children: List.generate(3, (i) {
            final v = ((_move.value + i * 0.15) % 1.0);
            final up = v < 0.5 ? v * 2 : (1 - v) * 2;
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 1),
              child: Transform.translate(
                offset: Offset(0, -up * 3),
                child: Container(
                  width: 4,
                  height: 4,
                  decoration: const BoxDecoration(
                    color: Color(0xFF7CA9FF),
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            );
          }),
        ),
      ),
    ];
  }
}

/// Paints the light bubbly 💧 teardrop: pointed top, round belly, glassy shine,
/// caustic glow at the base, rosy cheeks and a soft drop shadow.
class _DropPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final cx = w / 2;
    final bellyC = Offset(cx, h * 0.58);
    final bellyR = w * 0.40;
    final topPoint = Offset(cx, h * 0.06);

    // Teardrop path: sharp point at top, round belly at bottom. The bottom must
    // bulge DOWN (clockwise:false in screen coords) to close the belly.
    final path =
        Path()
          ..moveTo(topPoint.dx, topPoint.dy)
          ..cubicTo(
            cx - bellyR * 0.55,
            h * 0.22,
            bellyC.dx - bellyR,
            bellyC.dy - bellyR * 0.55,
            bellyC.dx - bellyR,
            bellyC.dy,
          )
          ..arcToPoint(
            Offset(bellyC.dx + bellyR, bellyC.dy),
            radius: Radius.circular(bellyR),
            clockwise: false,
          )
          ..cubicTo(
            bellyC.dx + bellyR,
            bellyC.dy - bellyR * 0.55,
            cx + bellyR * 0.55,
            h * 0.22,
            topPoint.dx,
            topPoint.dy,
          )
          ..close();

    // White halo behind the drop so it separates from ANY background
    // (light home cards, photos, dark mode). This is what makes it pop.
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.0
        ..color = Colors.white.withValues(alpha: 0.95)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.5),
    );

    // Soft drop shadow (deeper + larger so it reads as a floating button).
    canvas.drawShadow(
      path.shift(const Offset(0, 4)),
      const Color(0xFF0B3E8F),
      10,
      false,
    );

    // Body gradient — strong, saturated brand blue. Only a small bright core so
    // the drop stays clearly visible on white backgrounds.
    final body =
        Paint()
          ..shader = RadialGradient(
            center: const Alignment(-0.2, -0.35),
            radius: 0.95,
            colors: const [
              Color(0xFFBFE3FF),
              Color(0xFF4AA3FF),
              Color(0xFF1E74E6),
              Color(0xFF0B57C9),
            ],
            stops: const [0.0, 0.34, 0.72, 1.0],
          ).createShader(Rect.fromLTWH(0, 0, w, h));
    canvas.drawPath(path, body);

    // Rim light.
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = Colors.white.withValues(alpha: 0.45),
    );

    canvas.save();
    canvas.clipPath(path);

    // Caustic glow near the base.
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(cx, h * 0.82),
        width: w * 0.5,
        height: h * 0.14,
      ),
      Paint()
        ..color = const Color(0xFF9BD7FF).withValues(alpha: 0.55)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
    );

    // Glossy highlight (upper-left of the belly).
    canvas.save();
    canvas.translate(w * 0.34, h * 0.40);
    canvas.rotate(-0.28);
    canvas.drawOval(
      Rect.fromCenter(center: Offset.zero, width: w * 0.16, height: h * 0.26),
      Paint()
        ..color = Colors.white.withValues(alpha: 0.9)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 0.6),
    );
    canvas.restore();
    // Tiny sparkle.
    canvas.drawCircle(
      Offset(w * 0.52, h * 0.36),
      w * 0.035,
      Paint()..color = Colors.white.withValues(alpha: 0.95),
    );

    // Rosy cheeks.
    final cheek =
        Paint()
          ..color = const Color(0xFFFF789B).withValues(alpha: 0.45)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1);
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(w * 0.30, h * 0.68),
        width: w * 0.14,
        height: h * 0.08,
      ),
      cheek,
    );
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(w * 0.70, h * 0.68),
        width: w * 0.14,
        height: h * 0.08,
      ),
      cheek,
    );

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _DropPainter oldDelegate) => false;
}
