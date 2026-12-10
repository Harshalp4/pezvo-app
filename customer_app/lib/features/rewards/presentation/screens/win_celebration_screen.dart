import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/widgets/gold.dart';

/// "You won!" after a spin or scratch, in Pezvo's premium style: deep teal,
/// a gold-ringed medallion, gold confetti, the code in a gold-edged ticket and
/// a solid gold primary button. (Replaces the old forest-green screen with
/// emoji decorations.)
class WinCelebrationScreen extends StatefulWidget {
  final String rewardText; // e.g. "₹50 OFF"
  final String subtitle; // e.g. "on your next order"
  final String? couponCode; // e.g. "SPIN50"
  final String?
  validityText; // from the issued coupon, e.g. "Valid till 24 Dec • Min order ₹199"
  final String source; // "spin" or "scratch"
  final bool isBetterLuck;

  const WinCelebrationScreen({
    super.key,
    required this.rewardText,
    required this.subtitle,
    this.couponCode,
    this.validityText,
    this.source = 'spin',
    this.isBetterLuck = false,
  });

  @override
  State<WinCelebrationScreen> createState() => _WinCelebrationScreenState();
}

class _WinCelebrationScreenState extends State<WinCelebrationScreen>
    with TickerProviderStateMixin {
  late final AnimationController _intro = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );
  late final AnimationController _confetti = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2600),
  );
  bool _copied = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (MediaQuery.of(context).disableAnimations) {
        _intro.value = 1;
        _confetti.value = 1;
      } else {
        _intro.forward();
        if (!widget.isBetterLuck) _confetti.forward();
      }
    });
  }

  @override
  void dispose() {
    _intro.dispose();
    _confetti.dispose();
    super.dispose();
  }

  Future<void> _copy() async {
    final code = widget.couponCode;
    if (code == null) return;
    await Clipboard.setData(ClipboardData(text: code));
    if (!mounted) return;
    setState(() => _copied = true);
  }

  @override
  Widget build(BuildContext context) {
    final bl = widget.isBetterLuck;
    final pop = CurvedAnimation(parent: _intro, curve: Curves.elasticOut);
    final fade = CurvedAnimation(
      parent: _intro,
      curve: const Interval(.25, 1, curve: Curves.easeOut),
    );

    return Scaffold(
      body: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF07627A), AppColors.primary, Color(0xFF033B48)],
            stops: [0, .55, 1],
          ),
        ),
        child: Stack(
          children: [
            if (!bl)
              Positioned.fill(
                child: IgnorePointer(
                  child: AnimatedBuilder(
                    animation: _confetti,
                    builder:
                        (_, __) => CustomPaint(
                          painter: _ConfettiPainter(_confetti.value),
                        ),
                  ),
                ),
              ),
            SafeArea(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 28,
                    vertical: 24,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ScaleTransition(
                        scale: pop,
                        child: _Medallion(betterLuck: bl),
                      ),
                      const SizedBox(height: 22),
                      FadeTransition(
                        opacity: fade,
                        child: Column(
                          children: [
                            Text(
                              bl ? 'So close!' : 'You won!',
                              style: const TextStyle(
                                fontSize: 26,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              widget.rewardText,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: bl ? 26 : 44,
                                height: 1.1,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -.5,
                                color: bl ? Colors.white : GoldTones.light,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              widget.subtitle,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 15.5,
                                color: premiumSoft,
                              ),
                            ),
                            if (widget.couponCode != null) ...[
                              const SizedBox(height: 22),
                              GoldEdge(
                                radius: 16,
                                child: Container(
                                  color: const Color(0xFF0A3A45),
                                  padding: const EdgeInsets.fromLTRB(
                                    18,
                                    12,
                                    8,
                                    12,
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          const Text(
                                            'Coupon code',
                                            style: TextStyle(
                                              fontSize: 12,
                                              color: premiumSoft,
                                            ),
                                          ),
                                          Text(
                                            widget.couponCode!,
                                            style: const TextStyle(
                                              fontSize: 22,
                                              fontWeight: FontWeight.w700,
                                              letterSpacing: 2.5,
                                              color: GoldTones.light,
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(width: 10),
                                      TextButton.icon(
                                        onPressed: _copy,
                                        icon: Icon(
                                          _copied
                                              ? Icons.check_rounded
                                              : Icons.copy_rounded,
                                          size: 18,
                                        ),
                                        label: Text(
                                          _copied ? 'Copied' : 'Copy',
                                        ),
                                        style: TextButton.styleFrom(
                                          foregroundColor: Colors.white,
                                          minimumSize: const Size(44, 44),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                            if (widget.validityText != null) ...[
                              const SizedBox(height: 10),
                              Text(
                                widget.validityText!,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 13,
                                  color: premiumSoft,
                                ),
                              ),
                            ],
                            const SizedBox(height: 28),
                            if (!bl)
                              FilledButton(
                                onPressed: () {
                                  Navigator.of(context).pop();
                                  context.push('/order/services');
                                },
                                style: FilledButton.styleFrom(
                                  backgroundColor: AppColors.gold,
                                  foregroundColor: GoldTones.deep,
                                  minimumSize: const Size(double.infinity, 54),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                  textStyle: const TextStyle(
                                    fontFamily: 'Rubik',
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                child: const Text('Use now · Book a pickup'),
                              ),
                            if (!bl) const SizedBox(height: 10),
                            OutlinedButton(
                              onPressed: () => Navigator.of(context).pop(),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: Colors.white,
                                minimumSize: const Size(double.infinity, 52),
                                side: BorderSide(
                                  color: Colors.white.withValues(alpha: .45),
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(16),
                                ),
                                textStyle: const TextStyle(
                                  fontFamily: 'Rubik',
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              child: Text(
                                bl ? 'Try again tomorrow' : 'Save for later',
                              ),
                            ),
                            if (!bl) ...[
                              const SizedBox(height: 12),
                              const Text(
                                'Saved coupons apply automatically at checkout',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: premiumSoft,
                                ),
                              ),
                            ],
                          ],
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
    );
  }
}

/// Gold-ringed medallion: a gift for wins, a calm moon for "better luck".
class _Medallion extends StatelessWidget {
  const _Medallion({required this.betterLuck});
  final bool betterLuck;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 132,
      height: 132,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFF2D9B0), AppColors.gold, Color(0xFFA87A35)],
        ),
        boxShadow: [
          BoxShadow(
            color: AppColors.gold.withValues(alpha: .35),
            blurRadius: 30,
            spreadRadius: 2,
          ),
        ],
      ),
      child: Container(
        decoration: const BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            center: Alignment(-.3, -.4),
            colors: [Color(0xFF0B6F87), Color(0xFF033B48)],
          ),
        ),
        child: Icon(
          betterLuck ? Icons.nightlight_round : Icons.card_giftcard_rounded,
          size: 58,
          color: GoldTones.light,
        ),
      ),
    );
  }
}

/// Gold, aqua and white confetti falling and turning once.
class _ConfettiPainter extends CustomPainter {
  _ConfettiPainter(this.t);
  final double t;
  static final _pieces = List.generate(46, (i) {
    final r = Random(i * 7919 + 13);
    return (
      x: r.nextDouble(),
      delay: r.nextDouble() * .35,
      speed: .7 + r.nextDouble() * .6,
      drift: (r.nextDouble() - .5) * .18,
      spin: r.nextDouble() * pi * 4,
      w: 5 + r.nextDouble() * 6,
      colour:
          const [
            AppColors.gold,
            Color(0xFFF2D9B0),
            Color(0xFF5FC9D6),
            Colors.white,
          ][i % 4],
    );
  });

  @override
  void paint(Canvas canvas, Size size) {
    for (final p in _pieces) {
      final local = ((t - p.delay) / (1 - p.delay)).clamp(0.0, 1.0);
      if (local <= 0) continue;
      final y = -20 + local * p.speed * size.height * .9;
      final x = (p.x + p.drift * local) * size.width;
      final fadeOut = local > .85 ? (1 - local) / .15 : 1.0;
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(p.spin * local);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset.zero, width: p.w, height: p.w * .45),
          const Radius.circular(1.5),
        ),
        Paint()..color = p.colour.withValues(alpha: .9 * fadeOut),
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _ConfettiPainter old) => old.t != t;
}
