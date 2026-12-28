import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/constants/app_colors.dart';
import '../providers/rewards_provider.dart';
import '../../domain/models/rewards_models.dart';
import '../screens/win_celebration_screen.dart';

class SpinWheelCard extends ConsumerStatefulWidget {
  final bool compact;
  const SpinWheelCard({super.key, this.compact = false});

  @override
  ConsumerState<SpinWheelCard> createState() => _SpinWheelCardState();
}

class _SpinWheelCardState extends ConsumerState<SpinWheelCard>
    with TickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _rotationAnim;
  late AnimationController _glowController;
  Timer? _ticker;
  bool _isSpinning = false;
  SpinResultModel? _result;

  static const _segmentColors = [
    Color(0xFF10B981), // 10% OFF - green
    Color(0xFF6B7280), // Try Again - gray
    Color(0xFF8B5CF6), // 15% OFF - purple
    Color(0xFFEF4444), // 5% OFF - red
    Color(0xFF9CA3AF), // Try Again - gray
    Color(0xFFF59E0B), // 25% OFF - amber
    Color(0xFF3B82F6), // 20% OFF - blue
    Color(0xFF6B7280), // Try Again - gray
  ];

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3500),
    );
    _rotationAnim = Tween<double>(
      begin: 0,
      end: 0,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic));
    _glowController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    )..repeat(reverse: true);
    // Tick once a minute so the "next spin in …" countdown stays fresh
    _ticker = Timer.periodic(const Duration(seconds: 60), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    _glowController.dispose();
    _ticker?.cancel();
    super.dispose();
  }

  /// "Next spin in 13h 4m" — from nextAvailableAt, or next midnight as fallback.
  String _countdownLabel(DateTime? nextAt) {
    final target =
        nextAt?.toLocal() ??
        () {
          final now = DateTime.now();
          return DateTime(
            now.year,
            now.month,
            now.day,
          ).add(const Duration(days: 1));
        }();
    var diff = target.difference(DateTime.now());
    if (diff.isNegative) return 'SPIN NOW!';
    final h = diff.inHours;
    final m = diff.inMinutes % 60;
    if (h > 0) return 'NEXT SPIN IN ${h}h ${m}m';
    return 'NEXT SPIN IN ${m}m';
  }

  void _openSpinScreen() {
    Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => const _FullSpinScreen()));
  }

  // Maps API result to wheel segment index (0-7)
  // Segments: 0=10%OFF, 1=TryAgain, 2=15%OFF, 3=5%OFF,
  //           4=TryAgain, 5=25%OFF, 6=20%OFF, 7=TryAgain
  int _getSegmentIndex(SpinResultModel result) {
    final rt = result.rewardType;
    final rv = result.rewardValue;

    if (rt == '4' || rt == 'BetterLuck') {
      return [1, 4, 7][Random().nextInt(3)];
    }
    if (rt == '0' || rt == 'PercentDiscount') {
      if (rv <= 5) return 3; // 5% OFF
      if (rv <= 10) return 0; // 10% OFF
      if (rv <= 15) return 2; // 15% OFF
      if (rv <= 20) return 6; // 20% OFF
      return 5; // 25% OFF
    }
    return 1; // fallback
  }

  Future<void> _spin() async {
    if (_isSpinning) return;
    setState(() {
      _isSpinning = true;
      _result = null;
    });

    final repo = ref.read(rewardsRepositoryProvider);
    final response = await repo.spin();

    if (!mounted) return;

    if (response.isSuccess && response.data != null) {
      _result = response.data;

      // Map API result to the matching wheel segment index
      final segIdx = _getSegmentIndex(_result!);
      const segCount = 8;
      const sweep = 2 * pi / segCount;
      // Land in the middle of the target segment with slight random offset
      final targetAngle =
          segIdx * sweep + sweep * (0.3 + Random().nextDouble() * 0.4);
      // Wheel rotates clockwise; pointer is at top (0).
      // endAngle = full spins + offset so the target segment aligns with pointer
      final fullSpins = 5 + Random().nextInt(3);
      final endAngle = fullSpins * 2 * pi + (2 * pi - targetAngle);
      _rotationAnim = Tween<double>(begin: 0, end: endAngle).animate(
        CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic),
      );
      _controller.reset();
      await _controller.forward();
      HapticFeedback.heavyImpact();

      if (mounted) {
        ref.invalidate(spinStatusProvider);
        ref.invalidate(rewardsHubProvider);
        ref.invalidate(couponsProvider);
        _showResult();
      }
    } else {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(response.errorMessage),
            backgroundColor: AppColors.red,
          ),
        );
      }
    }

    if (mounted) setState(() => _isSpinning = false);
  }

  void _showResult() {
    if (_result == null) return;

    final rt = _result!.rewardType;
    final rv = _result!.rewardValue;

    // Better luck — show full-screen popup (same style, different content)
    if (rt == '4' || rt == 'BetterLuck') {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder:
              (_) => const WinCelebrationScreen(
                rewardText: 'Better Luck\nNext Time!',
                subtitle: 'Don\'t worry, try again tomorrow!',
                source: 'spin',
                isBetterLuck: true,
              ),
        ),
      );
      return;
    }

    // Build reward display text
    String rewardText = _result!.message;
    String subtitle = 'on your next order';
    if (rt == '1' || rt == 'FlatDiscount') {
      rewardText = '\u{20B9}${rv.toInt()} OFF';
    } else if (rt == '0' || rt == 'PercentDiscount') {
      rewardText = '${rv.toInt()}% OFF';
    } else if (rt == '2' || rt == 'FreeDelivery') {
      rewardText = 'FREE Delivery';
      subtitle = 'on your next order';
    } else if (rt == '5' || rt == 'WalletCredit') {
      rewardText = '\u{20B9}${rv.toInt()}';
      subtitle = 'added to your Pezvo Cash';
    }

    // Expiry and min order come from the coupon the server issued.
    final validityText = _result!.validityText;

    Navigator.of(context).push(
      MaterialPageRoute(
        builder:
            (_) => WinCelebrationScreen(
              rewardText: rewardText,
              subtitle: subtitle,
              couponCode: _result!.couponCode,
              validityText: validityText,
              source: 'spin',
            ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.compact) {
      return _buildCompact();
    }
    return _buildFull();
  }

  // ── Compact card for home screen (matching screenshot design) ──────────
  Widget _buildCompact() {
    return GestureDetector(
      onTap: _openSpinScreen,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 16),
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          // Pezvo premium: deep teal with a gold edge (was purple).
          gradient: const LinearGradient(
            colors: [Color(0xFF07627A), Color(0xFF044F60)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          border: Border.all(color: AppColors.gold, width: 1.6),
          borderRadius: BorderRadius.circular(18),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF044F60).withOpacity(0.25),
              blurRadius: 14,
              offset: const Offset(0, 5),
            ),
          ],
        ),
        child: Stack(
          children: [
            // Decorative circles
            Positioned(
              right: -20,
              top: -20,
              child: Container(
                width: 80,
                height: 80,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withOpacity(0.05),
                ),
              ),
            ),
            Positioned(
              right: 20,
              bottom: -30,
              child: Container(
                width: 60,
                height: 60,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withOpacity(0.03),
                ),
              ),
            ),
            // Content
            Row(
              children: [
                // Mini wheel
                SizedBox(
                  width: 70,
                  height: 70,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      CustomPaint(
                        size: const Size(70, 70),
                        painter: _MiniWheelPainter(_segmentColors),
                      ),
                      Container(
                        width: 26,
                        height: 26,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withOpacity(0.15),
                              blurRadius: 4,
                            ),
                          ],
                        ),
                        child: const Center(
                          child: Text(
                            'GO',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w900,
                              color: Color(0xFF044F60),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 16),
                // Text content
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Spin & Win Daily!',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: 18,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Spin once a day to win up to ${_WheelPainter.maxPercentOff}% off your next order',
                        style: TextStyle(
                          color: Colors.white.withOpacity(0.7),
                          fontSize: 12,
                          height: 1.3,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.accent,
                          borderRadius: BorderRadius.circular(24),
                        ),
                        child: const Text(
                          'Spin Now \u{2192}',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // ── Full spin wheel for spin screen ────────────────────────────────────
  Widget _buildFull() {
    final spinStatus = ref.watch(spinStatusProvider);
    final status = spinStatus.valueOrNull;
    final canSpin = status?.canSpin ?? true;
    final nextAt = status?.nextAvailableAt;

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF07627A), Color(0xFF044F60)],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
        border: Border.all(color: AppColors.gold, width: 1.6),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        children: [
          const Text(
            'Spin the Wheel!',
            style: TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w800,
              fontSize: 24,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            canSpin
                ? 'Tap the button to spin and win!'
                : 'Come back tomorrow for another spin!',
            style: TextStyle(
              color: Colors.white.withOpacity(0.7),
              fontSize: 14,
            ),
          ),
          const SizedBox(height: 24),
          // Wheel
          SizedBox(
            width: 300,
            height: 410,
            child: Stack(
              children: [
                // Easel stand + pedestal behind the wheel
                Positioned.fill(
                  child: CustomPaint(
                    painter: _StandPainter(
                      wheelDiameter: 250,
                      wheelCenterY: 158,
                    ),
                  ),
                ),
                // Wheel assembly, centered over the stand
                Positioned(
                  left: 0,
                  right: 0,
                  top: 24,
                  child: Center(
                    child: SizedBox(
                      width: 268,
                      height: 268,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          // Pulsing glow halo behind the wheel
                          AnimatedBuilder(
                            animation: _glowController,
                            builder: (_, __) {
                              final t = _glowController.value;
                              return Container(
                                width: 268,
                                height: 268,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  boxShadow: [
                                    BoxShadow(
                                      color: AppColors.accent.withOpacity(
                                        0.25 + 0.25 * t,
                                      ),
                                      blurRadius: 26 + 14 * t,
                                      spreadRadius: 2 + 4 * t,
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                          // Dark base disc under wheel for contrast
                          Container(
                            width: 256,
                            height: 256,
                            decoration: const BoxDecoration(
                              shape: BoxShape.circle,
                              color: Color(0xFF120A2E),
                            ),
                          ),
                          AnimatedBuilder(
                            animation: _rotationAnim,
                            builder:
                                (_, child) => Transform.rotate(
                                  angle: _rotationAnim.value,
                                  child: child,
                                ),
                            child: CustomPaint(
                              size: const Size(244, 244),
                              painter: _WheelPainter(),
                            ),
                          ),
                          // Center GO hub — gradient + gold ring
                          GestureDetector(
                            onTap: canSpin && !_isSpinning ? _spin : null,
                            child: Container(
                              width: 62,
                              height: 62,
                              decoration: BoxDecoration(
                                gradient: const RadialGradient(
                                  colors: [Colors.white, Color(0xFFEDE7FF)],
                                ),
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: const Color(0xFFFFB300),
                                  width: 3,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withOpacity(0.3),
                                    blurRadius: 12,
                                    spreadRadius: 1,
                                  ),
                                ],
                              ),
                              child: Center(
                                child: Text(
                                  _isSpinning ? '•••' : 'GO',
                                  style: const TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w900,
                                    color: Color(0xFF044F60),
                                    letterSpacing: 0.5,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          // Top pointer
                          Positioned(
                            top: 4,
                            child: CustomPaint(
                              size: const Size(28, 22),
                              painter: _PointerPainter(),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 28),
          _ChunkySpinButton(
            enabled: canSpin && !_isSpinning,
            label:
                _isSpinning
                    ? 'SPINNING...'
                    : (canSpin ? 'SPIN NOW!' : _countdownLabel(nextAt)),
            showClock: !canSpin && !_isSpinning,
            onTap: _spin,
          ),
        ],
      ),
    );
  }
}

// ── Mini wheel painter for compact card ─────────────────────────────────────

class _MiniWheelPainter extends CustomPainter {
  final List<Color> colors;
  _MiniWheelPainter(this.colors);

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2;
    final sweepAngle = 2 * pi / colors.length;

    for (var i = 0; i < colors.length; i++) {
      final rect = Rect.fromCircle(center: center, radius: radius);
      final shader = RadialGradient(
        colors: [Color.lerp(colors[i], Colors.white, 0.25)!, colors[i]],
      ).createShader(rect);
      canvas.drawArc(
        rect,
        -pi / 2 + i * sweepAngle,
        sweepAngle,
        true,
        Paint()..shader = shader,
      );
    }

    // Gold dividers between segments
    for (var i = 0; i < colors.length; i++) {
      canvas.save();
      canvas.translate(center.dx, center.dy);
      canvas.rotate(-pi / 2 + i * sweepAngle);
      canvas.drawLine(
        Offset.zero,
        Offset(0, -radius),
        Paint()
          ..color = const Color(0xFFFFD54A).withOpacity(0.7)
          ..strokeWidth = 1,
      );
      canvas.restore();
    }

    // Gold rim
    canvas.drawCircle(
      center,
      radius - 1,
      Paint()
        ..color = const Color(0xFFFFB300)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

// ── Full wheel painter ──────────────────────────────────────────────────────

class _WheelPainter extends CustomPainter {
  static const _segments = [
    ('10% OFF', Color(0xFF10B981)),
    ('Try Again', Color(0xFF6B7280)),
    ('15% OFF', Color(0xFF8B5CF6)),
    ('5% OFF', Color(0xFFEF4444)),
    ('Try Again', Color(0xFF9CA3AF)),
    ('25% OFF', Color(0xFFF59E0B)),
    ('20% OFF', Color(0xFF3B82F6)),
    ('Try Again', Color(0xFF6B7280)),
  ];

  /// Biggest % prize on the wheel (the wheel mirrors RewardsService's
  /// spin table, so the headline can't promise more than the server gives).
  static int get maxPercentOff => _segments
      .map((s) => int.tryParse(s.$1.split('%').first) ?? 0)
      .reduce((a, b) => a > b ? a : b);

  // Draws [text] curved along an arc of [radius], centered on [midAngle].
  static void _drawCurvedText(
    Canvas canvas,
    Offset center,
    double radius,
    double midAngle,
    String text,
    TextStyle style,
  ) {
    final painters = <TextPainter>[];
    double totalWidth = 0;
    for (final ch in text.split('')) {
      final tp = TextPainter(
        text: TextSpan(text: ch, style: style),
        textDirection: TextDirection.ltr,
      )..layout();
      painters.add(tp);
      totalWidth += tp.width;
    }

    final totalAngle = totalWidth / radius;
    var angle = midAngle - totalAngle / 2;

    for (final tp in painters) {
      final charAngle = tp.width / radius;
      final a = angle + charAngle / 2;
      canvas.save();
      canvas.translate(
        center.dx + radius * cos(a),
        center.dy + radius * sin(a),
      );
      canvas.rotate(a + pi / 2);
      tp.paint(canvas, Offset(-tp.width / 2, -tp.height / 2));
      canvas.restore();
      angle += charAngle;
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2;
    final sweepAngle = 2 * pi / _segments.length;

    for (var i = 0; i < _segments.length; i++) {
      final baseColor = _segments[i].$2;
      final rect = Rect.fromCircle(center: center, radius: radius);
      final startAngle = -pi / 2 + i * sweepAngle;

      // Glossy radial gradient: lighter at hub, richer at rim for 3D depth
      final shader = RadialGradient(
        colors: [
          Color.lerp(baseColor, Colors.white, 0.28)!,
          baseColor,
          Color.lerp(baseColor, Colors.black, 0.18)!,
        ],
        stops: const [0.0, 0.7, 1.0],
      ).createShader(rect);

      canvas.drawArc(
        rect,
        startAngle,
        sweepAngle,
        true,
        Paint()..shader = shader,
      );

      // Curved text along the arc, centered on the segment bisector
      _drawCurvedText(
        canvas,
        center,
        radius * 0.72,
        startAngle + sweepAngle / 2,
        _segments[i].$1,
        TextStyle(
          color: Colors.white,
          fontSize: 13,
          fontWeight: FontWeight.w800,
          shadows: [
            Shadow(
              color: Colors.black.withOpacity(0.4),
              blurRadius: 2,
              offset: const Offset(0, 1),
            ),
          ],
        ),
      );
    }

    // Gold dividers between segments
    for (var i = 0; i < _segments.length; i++) {
      canvas.save();
      canvas.translate(center.dx, center.dy);
      canvas.rotate(-pi / 2 + i * sweepAngle);
      canvas.drawLine(
        Offset.zero,
        Offset(0, -radius),
        Paint()
          ..color = const Color(0xFFFFD54A).withOpacity(0.85)
          ..strokeWidth = 2,
      );
      canvas.restore();
    }

    // Gold rim
    canvas.drawCircle(
      center,
      radius - 1.5,
      Paint()
        ..shader = const SweepGradient(
          colors: [
            Color(0xFFFFE082),
            Color(0xFFFFB300),
            Color(0xFFFFE082),
            Color(0xFFFFB300),
            Color(0xFFFFE082),
          ],
        ).createShader(Rect.fromCircle(center: center, radius: radius))
        ..style = PaintingStyle.stroke
        ..strokeWidth = 6,
    );

    // LED bulb dots around the rim
    const bulbCount = 16;
    for (var i = 0; i < bulbCount; i++) {
      final a = -pi / 2 + (2 * pi / bulbCount) * i;
      final bulbCenter = Offset(
        center.dx + (radius - 4) * cos(a),
        center.dy + (radius - 4) * sin(a),
      );
      // glow
      canvas.drawCircle(
        bulbCenter,
        4.5,
        Paint()
          ..color = Colors.white.withOpacity(0.55)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
      );
      canvas.drawCircle(bulbCenter, 2.6, Paint()..color = Colors.white);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

// ── Easel stand + pedestal behind/below the wheel ───────────────────────────

class _StandPainter extends CustomPainter {
  // wheelDiameter sits centered horizontally, with its center at [wheelCenterY]
  final double wheelDiameter;
  final double wheelCenterY;

  _StandPainter({required this.wheelDiameter, required this.wheelCenterY});

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final r = wheelDiameter / 2;
    final wheelCenter = Offset(cx, wheelCenterY);

    final shadow =
        Paint()
          ..color = Colors.black.withOpacity(0.30)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8);

    // Vertical gradient that gives the white parts a soft 3D shading.
    Paint metalPaint(Rect bounds) =>
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFFFFFFFF), Color(0xFFD9D6E6)],
          ).createShader(bounds);

    // Geometry anchors
    final pedestalCenter = Offset(cx, wheelCenter.dy + r + 52);
    final legTopY = wheelCenter.dy + r * 0.25; // start behind lower wheel
    final legBottomY = pedestalCenter.dy - 4;

    // ── Two thick tapered legs (A-frame), connected to the pedestal ──
    void drawLeg(double sign) {
      final topX = cx + sign * r * 0.28; // near-center top (behind wheel)
      final bottomX = cx + sign * r * 0.62; // splayed base
      const topHalf = 9.0;
      const bottomHalf = 15.0;
      final path =
          Path()
            ..moveTo(topX - topHalf, legTopY)
            ..lineTo(topX + topHalf, legTopY)
            ..lineTo(bottomX + bottomHalf, legBottomY)
            ..lineTo(bottomX - bottomHalf, legBottomY)
            ..close();
      canvas.drawPath(path.shift(const Offset(0, 5)), shadow);
      canvas.drawPath(path, metalPaint(path.getBounds()));
      // inner edge shading for roundness
      canvas.drawPath(
        path,
        Paint()
          ..color = Colors.black.withOpacity(0.05)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
    }

    drawLeg(-1);
    drawLeg(1);

    // ── Pedestal: stacked ellipses for a 3D puck ──
    final baseW = r * 1.7;
    // bottom (darker, slightly lower) gives thickness
    final lowerRect = Rect.fromCenter(
      center: pedestalCenter.translate(0, 9),
      width: baseW,
      height: 46,
    );
    canvas.drawOval(lowerRect.shift(const Offset(0, 6)), shadow);
    canvas.drawOval(lowerRect, Paint()..color = const Color(0xFFB9B5CC));
    // top platform
    final topRect = Rect.fromCenter(
      center: pedestalCenter,
      width: baseW,
      height: 46,
    );
    canvas.drawOval(topRect, metalPaint(topRect));
    // rim highlight
    canvas.drawOval(
      topRect,
      Paint()
        ..color = Colors.white.withOpacity(0.7)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );

    // raised hub the wheel "mounts" on
    final hubRect = Rect.fromCenter(
      center: pedestalCenter.translate(0, -10),
      width: 64,
      height: 30,
    );
    canvas.drawOval(hubRect, Paint()..color = const Color(0xFFEDEAF6));
    canvas.drawOval(
      hubRect,
      Paint()
        ..color = Colors.black.withOpacity(0.06)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );

    // center knob with highlight + gold ring
    final knobCenter = pedestalCenter.translate(0, -12);
    canvas.drawCircle(
      knobCenter,
      14,
      Paint()
        ..shader = const RadialGradient(
          colors: [Color(0xFF34D399), Color(0xFF059669)],
          center: Alignment(-0.3, -0.4),
        ).createShader(Rect.fromCircle(center: knobCenter, radius: 14)),
    );
    canvas.drawCircle(
      knobCenter,
      14,
      Paint()
        ..color = const Color(0xFFFFD54A)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5,
    );
    // glint
    canvas.drawCircle(
      knobCenter.translate(-4, -4),
      3.5,
      Paint()..color = Colors.white.withOpacity(0.7),
    );
  }

  @override
  bool shouldRepaint(covariant _StandPainter old) =>
      old.wheelDiameter != wheelDiameter || old.wheelCenterY != wheelCenterY;
}

class _PointerPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final path =
        Path()
          ..moveTo(size.width / 2, size.height)
          ..lineTo(0, 0)
          ..lineTo(size.width, 0)
          ..close();

    // Drop shadow
    canvas.drawPath(
      path.shift(const Offset(0, 2)),
      Paint()
        ..color = Colors.black.withOpacity(0.35)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
    );

    // Gold gradient fill
    canvas.drawPath(
      path,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFFFE082), Color(0xFFFFA000)],
        ).createShader(Offset.zero & size),
    );

    // White rim
    canvas.drawPath(
      path,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

// ── Chunky 3D spin button (CRED-style pressed look) ─────────────────────────

class _ChunkySpinButton extends StatefulWidget {
  final bool enabled;
  final String label;
  final bool showClock;
  final VoidCallback onTap;

  const _ChunkySpinButton({
    required this.enabled,
    required this.label,
    this.showClock = false,
    required this.onTap,
  });

  @override
  State<_ChunkySpinButton> createState() => _ChunkySpinButtonState();
}

class _ChunkySpinButtonState extends State<_ChunkySpinButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.enabled;
    const faceTop = Color(0xFFFFD54A);
    const faceBottom = Color(0xFFFFB300);
    const baseColor = Color(0xFFB37400); // darker "edge" under the face
    final depth = _pressed ? 3.0 : 8.0;

    return GestureDetector(
      onTapDown: enabled ? (_) => setState(() => _pressed = true) : null,
      onTapUp: enabled ? (_) => setState(() => _pressed = false) : null,
      onTapCancel: enabled ? () => setState(() => _pressed = false) : null,
      onTap: enabled ? widget.onTap : null,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 60),
        width: double.infinity,
        margin: EdgeInsets.only(top: 8 - depth + 8, bottom: depth),
        decoration: BoxDecoration(
          color: enabled ? baseColor : Colors.white.withOpacity(0.10),
          borderRadius: BorderRadius.circular(18),
          boxShadow: [
            BoxShadow(
              color: enabled ? baseColor.withOpacity(0.0) : Colors.transparent,
              offset: Offset(0, depth),
            ),
          ],
        ),
        // The visible "face" sits above the base by `depth`
        child: Transform.translate(
          offset: Offset(0, -depth),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 16),
            decoration: BoxDecoration(
              gradient:
                  enabled
                      ? const LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [faceTop, faceBottom],
                      )
                      : null,
              color: enabled ? null : const Color(0xFF2A1C55),
              border:
                  enabled
                      ? null
                      : Border.all(
                        color: Colors.white.withOpacity(0.18),
                        width: 1.5,
                      ),
              borderRadius: BorderRadius.circular(18),
              boxShadow:
                  enabled
                      ? [
                        BoxShadow(
                          color: baseColor,
                          offset: Offset(0, depth),
                          blurRadius: 0,
                        ),
                      ]
                      : null,
            ),
            child: Center(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (widget.showClock) ...[
                    Icon(
                      Icons.lock_clock_rounded,
                      size: 18,
                      color: Colors.white.withOpacity(0.55),
                    ),
                    const SizedBox(width: 8),
                  ],
                  Text(
                    widget.label,
                    style: TextStyle(
                      fontWeight: FontWeight.w900,
                      fontSize: 16,
                      letterSpacing: 0.5,
                      color:
                          enabled
                              ? const Color(0xFF5A3A00)
                              : Colors.white.withOpacity(0.55),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ── Full spin screen ────────────────────────────────────────────────────────

class _FullSpinScreen extends ConsumerStatefulWidget {
  const _FullSpinScreen();

  @override
  ConsumerState<_FullSpinScreen> createState() => _FullSpinScreenState();
}

class _FullSpinScreenState extends ConsumerState<_FullSpinScreen> {
  @override
  void initState() {
    super.initState();
    // Refresh spin availability whenever the screen opens
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.invalidate(spinStatusProvider);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0F0825),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text(
          'Spin & Win',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
        ),
      ),
      body: const Center(
        child: SingleChildScrollView(
          padding: EdgeInsets.all(16),
          child: SpinWheelCard(compact: false),
        ),
      ),
    );
  }
}
