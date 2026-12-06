import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/theme/app_color_scheme.dart';
import '../../../../core/widgets/gold.dart';
import '../../../orders/presentation/providers/create_order_provider.dart';
import '../../domain/offer_ribbon.dart';
import '../providers/offer_ribbons_provider.dart';

/// "Add ₹X more to use CODE" with a gold progress bar, shown while the basket
/// subtotal is under the linked promo's minimum order.
///
/// Uses the summary ribbon whose code is applied, else the first summary
/// ribbon with a minimum. Hidden when the subtotal is 0 (no counted items yet,
/// so there's no bill to compare against).
class UnlockBar extends ConsumerWidget {
  const UnlockBar({
    super.key,
    required this.subtotal,
    this.margin = EdgeInsets.zero,
  });
  final double subtotal;
  final EdgeInsetsGeometry margin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (subtotal <= 0) return const SizedBox.shrink();
    final code = ref.watch(createOrderFlowProvider.select((f) => f.couponCode));
    final candidates =
        ref
            .watch(offerRibbonsForScreenProvider('summary'))
            .where(
              (r) =>
                  r.hasCode &&
                  r.minOrderAmount > 0 &&
                  subtotal < r.minOrderAmount,
            )
            .toList();
    if (candidates.isEmpty) return const SizedBox.shrink();
    // Another code is already on the order (one offer per order): don't
    // push a different offer at the customer.
    if (code != null && !candidates.any((r) => r.isApplied(code))) {
      return const SizedBox.shrink();
    }
    final OfferRibbon r =
        candidates.where((r) => r.isApplied(code)).firstOrNull ??
        candidates.first;
    final missing = r.minOrderAmount - subtotal;
    final c = context.colors;
    final label = 'Add ${rupees(missing)} more to use ${r.code}';
    return Padding(
      padding: margin,
      child: Semantics(
        label: label,
        excludeSemantics: true,
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
          decoration: BoxDecoration(
            color: c.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.gold.withValues(alpha: .55)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.lock_open_rounded,
                    size: 16,
                    color: GoldTones.text(context),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        children: [
                          const TextSpan(text: 'Add '),
                          TextSpan(
                            text: rupees(missing),
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                          TextSpan(text: ' more to use ${r.code}'),
                        ],
                      ),
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: c.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: (subtotal / r.minOrderAmount).clamp(0.0, 1.0),
                  minHeight: 6,
                  backgroundColor: AppColors.gold.withValues(alpha: .18),
                  valueColor: const AlwaysStoppedAnimation(AppColors.gold),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
