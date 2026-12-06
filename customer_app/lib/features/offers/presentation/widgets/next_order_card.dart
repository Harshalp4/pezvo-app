import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/theme/app_color_scheme.dart';
import '../../../../core/widgets/gold.dart';
import '../../../orders/presentation/providers/create_order_provider.dart';
import '../../domain/offer_ribbon.dart';
import '../offer_actions.dart';
import '../providers/offer_ribbons_provider.dart';

/// Dashed gold "NEXT ORDER" card on order tracking, for ribbons an admin put
/// on `order_card`. Applying saves the code for the next booking; it never
/// touches the running order.
class NextOrderCard extends ConsumerWidget {
  const NextOrderCard({super.key, this.margin = EdgeInsets.zero});
  final EdgeInsetsGeometry margin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ribbons = ref.watch(offerRibbonsForScreenProvider('order_card'));
    if (ribbons.isEmpty) return const SizedBox.shrink();
    final r = ribbons.first;
    final c = context.colors;
    final saved = r.isApplied(
      ref.watch(createOrderFlowProvider.select((f) => f.couponCode)),
    );
    final gold = GoldTones.text(context);
    return Padding(
      padding: margin,
      child: Semantics(
        container: true,
        label:
            'Next order offer: ${r.text}${r.hasCode ? '. Code ${r.code}' : ''}',
        child: CustomPaint(
          painter: _DashedBorder(color: AppColors.gold),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'NEXT ORDER',
                        style: TextStyle(
                          fontSize: 11,
                          letterSpacing: 1.6,
                          fontWeight: FontWeight.w800,
                          color: gold,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        r.text,
                        style: TextStyle(
                          fontSize: 14,
                          height: 1.3,
                          fontWeight: FontWeight.w600,
                          color: c.textPrimary,
                        ),
                      ),
                      if (r.hasCode) ...[
                        const SizedBox(height: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.gold.withValues(alpha: .16),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            saved ? '${r.code} · saved' : r.code!,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              letterSpacing: .8,
                              color: gold,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (!saved && r.actionType != OfferAction.none)
                  TextButton(
                    onPressed:
                        () => runOfferAction(
                          context,
                          ref,
                          r,
                          navigate: false,
                          screen: 'order_card',
                        ),
                    style: TextButton.styleFrom(
                      minimumSize: const Size(64, 44),
                      foregroundColor: c.primary,
                      textStyle: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    child: Text(
                      r.actionType == OfferAction.applyCode ? 'SAVE' : 'VIEW',
                      semanticsLabel:
                          r.actionType == OfferAction.applyCode
                              ? 'Save ${r.code} for your next order'
                              : null,
                    ),
                  ),
                if (r.dismissible)
                  IconButton(
                    onPressed:
                        () => ref
                            .read(hiddenOfferRibbonsProvider.notifier)
                            .hide(r),
                    tooltip: 'Hide for today',
                    constraints: const BoxConstraints(
                      minWidth: 44,
                      minHeight: 44,
                    ),
                    icon: Icon(
                      Icons.close_rounded,
                      size: 18,
                      color: c.textSecondary,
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

class _DashedBorder extends CustomPainter {
  _DashedBorder({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint =
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5;
    final path =
        Path()..addRRect(
          RRect.fromRectAndRadius(
            Offset.zero & size,
            const Radius.circular(14),
          ).deflate(.75),
        );
    for (final metric in path.computeMetrics()) {
      var d = 0.0;
      while (d < metric.length) {
        canvas.drawPath(metric.extractPath(d, d + 6), paint);
        d += 10;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorder old) => old.color != color;
}
