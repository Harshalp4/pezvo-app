import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../orders/presentation/providers/create_order_provider.dart';
import '../../domain/offer_ribbon.dart';
import '../offer_actions.dart';
import '../providers/offer_ribbons_provider.dart';
import 'offer_palette.dart';
import 'offer_ribbon_bar.dart';

/// Top of Home: the gold ticket when the (only) home ribbon asks for it,
/// otherwise the regular ribbon / ticker.
class OfferHomeTop extends ConsumerWidget {
  const OfferHomeTop({super.key, this.margin = EdgeInsets.zero});
  final EdgeInsetsGeometry margin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ribbons = ref.watch(offerRibbonsForScreenProvider('home'));
    if (ribbons.isEmpty) return const SizedBox.shrink();
    if (ribbons.length == 1 && ribbons.first.isTicket) {
      return Padding(
        padding: margin,
        child: OfferTicket(ribbon: ribbons.first),
      );
    }
    return OfferRibbonBar(screen: 'home', margin: margin);
  }
}

/// Coupon ticket: gold left part (title + subtitle), dashed divider, stub
/// with the code and CLAIM. Claiming applies the code and stamps CLAIMED.
class OfferTicket extends ConsumerStatefulWidget {
  const OfferTicket({super.key, required this.ribbon});
  final OfferRibbon ribbon;

  @override
  ConsumerState<OfferTicket> createState() => _OfferTicketState();
}

class _OfferTicketState extends ConsumerState<OfferTicket>
    with SingleTickerProviderStateMixin {
  late final AnimationController _stamp = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 380),
    value: 1,
  );

  @override
  void dispose() {
    _stamp.dispose();
    super.dispose();
  }

  void _claim() {
    final r = widget.ribbon;
    if (r.actionType == OfferAction.applyCode && r.hasCode) {
      if (!MediaQuery.of(context).disableAnimations) _stamp.forward(from: 0);
      // Apply, let the CLAIMED stamp land, then open booking.
      applyOfferCode(
        context,
        ref,
        r,
        navigate: false,
        message: '${r.code} claimed',
      );
      Future.delayed(const Duration(milliseconds: 700), () {
        if (mounted) openBookingForOffer(context, ref);
      });
    } else {
      runOfferAction(context, ref, r, screen: 'home');
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.ribbon;
    final claimed = r.isApplied(
      ref.watch(createOrderFlowProvider.select((f) => f.couponCode)),
    );
    final dark = Theme.of(context).brightness == Brightness.dark;
    final stubBg = dark ? const Color(0xFF2A2214) : const Color(0xFFFFF8EC);
    final stubText = dark ? OfferPalette.tealLight : OfferPalette.goldText;
    return Semantics(
      container: true,
      label:
          'Offer ticket: ${r.ticketTitle ?? r.text}. ${r.ticketSubtitle ?? ''}'
          '${r.hasCode ? ' Code ${r.code}.' : ''}${claimed ? ' Claimed.' : ''}',
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: AppColors.primary.withValues(alpha: .18),
              blurRadius: 14,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: ClipPath(
          clipper: _TicketClipper(stubFraction: .32),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  flex: 68,
                  child: Container(
                    decoration: const BoxDecoration(
                      gradient: OfferPalette.goldGradient,
                    ),
                    padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          r.ticketTitle ?? r.text,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 26,
                            height: 1.05,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -.5,
                            color: OfferPalette.goldText,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          r.ticketSubtitle ??
                              (r.ticketTitle != null ? r.text : ''),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            height: 1.3,
                            fontWeight: FontWeight.w600,
                            color: OfferPalette.goldText.withValues(alpha: .8),
                          ),
                        ),
                        // Real end date only (shown when within 7 days).
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: Transform.translate(
                              offset: const Offset(-6, 0),
                              child: OfferCountdownChip(
                                ribbon: r,
                                palette: OfferPalette.of(context, 'gold'),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                CustomPaint(
                  painter: _DashedLine(
                    color: dark ? AppColors.gold : const Color(0xFFC99446),
                  ),
                  child: const SizedBox(width: 1.5),
                ),
                Expanded(
                  flex: 32,
                  child: Container(
                    color: stubBg,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 10,
                    ),
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              'CODE',
                              style: TextStyle(
                                fontSize: 10,
                                letterSpacing: 1.4,
                                fontWeight: FontWeight.w700,
                                color: stubText.withValues(alpha: .7),
                              ),
                            ),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                r.code ?? '',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: .6,
                                  color: stubText,
                                ),
                              ),
                            ),
                            const SizedBox(height: 4),
                            if (!claimed)
                              TextButton(
                                onPressed: _claim,
                                style: TextButton.styleFrom(
                                  backgroundColor: AppColors.primary,
                                  foregroundColor: Colors.white,
                                  minimumSize: const Size(64, 44),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  textStyle: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 1,
                                  ),
                                ),
                                child: Text(
                                  r.actionType == OfferAction.applyCode
                                      ? 'CLAIM'
                                      : 'VIEW',
                                  semanticsLabel: 'Claim ${r.code ?? 'offer'}',
                                ),
                              )
                            else
                              const SizedBox(height: 44),
                          ],
                        ),
                        if (claimed)
                          ScaleTransition(
                            scale: Tween(begin: 1.6, end: 1.0).animate(
                              CurvedAnimation(
                                parent: _stamp,
                                curve: Curves.easeOutBack,
                              ),
                            ),
                            child: Transform.rotate(
                              angle: -12 * math.pi / 180,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  border: Border.all(
                                    color: const Color(0xFF0B7A45),
                                    width: 2,
                                  ),
                                  borderRadius: BorderRadius.circular(6),
                                  color: stubBg.withValues(alpha: .85),
                                ),
                                child: const Text(
                                  'CLAIMED',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: 1.6,
                                    color: Color(0xFF0B7A45),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Rounded ticket with two half-circle notches at the divider.
class _TicketClipper extends CustomClipper<Path> {
  _TicketClipper({required this.stubFraction});
  final double stubFraction;

  @override
  Path getClip(Size size) {
    const r = 9.0;
    final x = size.width * (1 - stubFraction);
    final body =
        Path()..addRRect(
          RRect.fromRectAndRadius(
            Offset.zero & size,
            const Radius.circular(16),
          ),
        );
    final notches =
        Path()
          ..addOval(Rect.fromCircle(center: Offset(x, 0), radius: r))
          ..addOval(Rect.fromCircle(center: Offset(x, size.height), radius: r));
    return Path.combine(PathOperation.difference, body, notches);
  }

  @override
  bool shouldReclip(_TicketClipper old) => old.stubFraction != stubFraction;
}

class _DashedLine extends CustomPainter {
  _DashedLine({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint =
        Paint()
          ..color = color
          ..strokeWidth = size.width;
    var y = 10.0;
    while (y < size.height - 10) {
      canvas.drawLine(
        Offset(size.width / 2, y),
        Offset(size.width / 2, math.min(y + 5, size.height - 10)),
        paint,
      );
      y += 9;
    }
  }

  @override
  bool shouldRepaint(_DashedLine old) => old.color != color;
}
