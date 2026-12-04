import 'package:flutter/material.dart';
import '../constants/app_colors.dart';

/// "Bubbles" — Pezvo's friendly soap-bubble mascot, drawn entirely with
/// widgets + a tiny [CustomPainter] so it needs no image asset and stays crisp
/// at any size. Used to guide the first-time coach-mark tour.
///
/// When [cheering] is true the expression switches to happy closed-arc eyes
/// for the celebratory finale.
class PezvoMascot extends StatelessWidget {
  final double size;
  final bool cheering;

  const PezvoMascot({super.key, this.size = 48, this.cheering = false});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppColors.primaryLight, AppColors.primary],
        ),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withOpacity(0.35),
            blurRadius: size * 0.18,
            offset: Offset(0, size * 0.06),
          ),
        ],
      ),
      child: CustomPaint(painter: _MascotFacePainter(cheering: cheering)),
    );
  }
}

class _MascotFacePainter extends CustomPainter {
  final bool cheering;
  _MascotFacePainter({required this.cheering});

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    // Soap-bubble highlight (top-left sheen).
    final sheen = Paint()..color = Colors.white.withOpacity(0.45);
    canvas.drawCircle(Offset(w * 0.32, h * 0.30), w * 0.11, sheen);
    canvas.drawCircle(
      Offset(w * 0.46, h * 0.22),
      w * 0.05,
      Paint()..color = Colors.white.withOpacity(0.30),
    );

    final eyePaint = Paint()..color = Colors.white;
    final eyeStroke =
        Paint()
          ..color = Colors.white
          ..strokeWidth = w * 0.05
          ..strokeCap = StrokeCap.round
          ..style = PaintingStyle.stroke;

    final leftEye = Offset(w * 0.38, h * 0.50);
    final rightEye = Offset(w * 0.62, h * 0.50);

    if (cheering) {
      // Happy upward arcs for eyes.
      for (final c in [leftEye, rightEye]) {
        final r = Rect.fromCircle(center: c, radius: w * 0.08);
        canvas.drawArc(r, 3.6, 2.1, false, eyeStroke);
      }
    } else {
      canvas.drawCircle(leftEye, w * 0.055, eyePaint);
      canvas.drawCircle(rightEye, w * 0.055, eyePaint);
    }

    // Smile.
    final smile =
        Paint()
          ..color = Colors.white
          ..strokeWidth = w * 0.055
          ..strokeCap = StrokeCap.round
          ..style = PaintingStyle.stroke;
    final smileRect = Rect.fromCircle(
      center: Offset(w * 0.5, h * (cheering ? 0.58 : 0.62)),
      radius: w * (cheering ? 0.16 : 0.13),
    );
    canvas.drawArc(smileRect, 0.35, 2.44, false, smile);
  }

  @override
  bool shouldRepaint(_MascotFacePainter old) => old.cheering != cheering;
}
