import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../constants/app_colors.dart';
import '../providers/app_config_provider.dart';
import '../services/analytics.dart';
import '../theme/app_color_scheme.dart';
import '../../features/orders/presentation/providers/create_order_provider.dart';
import 'gold.dart';

// Customer extras switched on/off (and worded) from web admin → Settings.

/// Savings jar: a glass jar that fills with gold as the customer saves with
/// Pezvo (coupons, coins, wallet). Fills toward the next ₹500 step.
class SavingsJar extends StatelessWidget {
  const SavingsJar({super.key, required this.saved, this.size = 34});
  final double saved;
  final double size;

  static double nextStep(double saved) => (((saved / 500).floor()) + 1) * 500.0;

  @override
  Widget build(BuildContext context) {
    final step = nextStep(saved);
    final fill = (saved - (step - 500)) / 500;
    return SizedBox(
      width: size * .8,
      height: size,
      child: CustomPaint(
        painter: _JarPainter(
          fill: saved <= 0 ? 0 : fill.clamp(.08, 1.0),
          glass: context.colors.primary,
        ),
      ),
    );
  }
}

class _JarPainter extends CustomPainter {
  _JarPainter({required this.fill, required this.glass});
  final double fill;
  final Color glass;

  @override
  void paint(Canvas canvas, Size s) {
    final w = s.width, h = s.height;
    final body = RRect.fromRectAndCorners(
      Rect.fromLTWH(w * .06, h * .22, w * .88, h * .76),
      topLeft: Radius.circular(w * .22),
      topRight: Radius.circular(w * .22),
      bottomLeft: Radius.circular(w * .18),
      bottomRight: Radius.circular(w * .18),
    );
    // Gold coins inside, up to the fill level.
    canvas.save();
    canvas.clipRRect(body);
    final top = body.bottom - body.height * fill;
    canvas.drawRect(
      Rect.fromLTRB(body.left, top, body.right, body.bottom),
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFF2D9B0), AppColors.gold, Color(0xFFA87A35)],
        ).createShader(Rect.fromLTRB(0, top, w, body.bottom)),
    );
    // Coin edges.
    final edge =
        Paint()
          ..color = const Color(0xFF896026).withValues(alpha: .45)
          ..strokeWidth = 1;
    for (var y = body.bottom - h * .1; y > top + 2; y -= h * .12) {
      canvas.drawLine(Offset(body.left, y), Offset(body.right, y), edge);
    }
    canvas.restore();
    final stroke =
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(1.4, w * .07)
          ..color = glass;
    canvas.drawRRect(body, stroke);
    // Lid.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(w * .18, h * .04, w * .64, h * .14),
        Radius.circular(h * .04),
      ),
      Paint()..color = AppColors.gold,
    );
  }

  @override
  bool shouldRepaint(covariant _JarPainter old) =>
      old.fill != fill || old.glass != glass;
}

/// Festive banner on home: teal with a gold edge, title + line, and an
/// optional promo code that is applied to the next booking on tap.
class FestiveBanner extends ConsumerWidget {
  const FestiveBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watch(appConfigProvider);
    if (!config.festiveBannerLive()) return const SizedBox.shrink();
    final code = config.festiveBannerCode;
    final applied =
        code != null &&
        ref.watch(createOrderFlowProvider.select((f) => f.couponCode)) == code;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: PremiumCard(
        radius: 20,
        padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
        semanticLabel:
            '${config.festiveBannerTitle}. ${config.festiveBannerSubtitle}',
        onTap: () {
          Analytics().track('festive_banner_tapped', {'code': code});
          if (code != null && !applied) {
            ref.read(createOrderFlowProvider.notifier).setCouponCode(code);
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('$code will be applied to your next booking'),
                behavior: SnackBarBehavior.floating,
              ),
            );
          }
          context.go('/home/services');
        },
        child: Row(
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: const LinearGradient(
                  colors: [Color(0xFFF2D9B0), AppColors.gold],
                ),
                boxShadow: [
                  BoxShadow(
                    color: AppColors.gold.withValues(alpha: .35),
                    blurRadius: 12,
                  ),
                ],
              ),
              child: const Icon(
                Icons.auto_awesome_rounded,
                color: Color(0xFF30200B),
                size: 24,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    config.festiveBannerTitle,
                    style: const TextStyle(
                      fontSize: 16.5,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    config.festiveBannerSubtitle,
                    style: const TextStyle(
                      fontSize: 13,
                      height: 1.3,
                      color: premiumSoft,
                    ),
                  ),
                  if (code != null) ...[
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: GoldTones.light, width: 1.2),
                      ),
                      child: Text(
                        applied ? '$code applied' : 'Use $code',
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: .4,
                          color: GoldTones.light,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const Icon(Icons.chevron_right_rounded, color: Colors.white),
          ],
        ),
      ),
    );
  }
}

/// Care promise seal: gold medal badge with the promise, on the Order
/// Summary and Order Detail.
class CarePromiseSeal extends ConsumerWidget {
  const CarePromiseSeal({super.key, this.margin = EdgeInsets.zero});
  final EdgeInsets margin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watch(appConfigProvider);
    if (!config.carePromiseEnabled) return const SizedBox.shrink();
    final c = context.colors;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: margin,
      child: Semantics(
        container: true,
        label: '${config.carePromiseTitle}. ${config.carePromiseText}',
        excludeSemantics: true,
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 12, 14, 12),
          decoration: BoxDecoration(
            color: AppColors.gold.withValues(alpha: dark ? .10 : .09),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: AppColors.gold.withValues(alpha: .7),
              width: 1.2,
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 40,
                height: 40,
                padding: const EdgeInsets.all(2.5),
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      Color(0xFFF2D9B0),
                      AppColors.gold,
                      Color(0xFFA87A35),
                    ],
                  ),
                ),
                child: Container(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: dark ? const Color(0xFF143A43) : AppColors.primary,
                  ),
                  child: const Icon(
                    Icons.verified_rounded,
                    size: 20,
                    color: GoldTones.light,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      config.carePromiseTitle,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: GoldTones.text(context),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      config.carePromiseText,
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.35,
                        color: c.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
