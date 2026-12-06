import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/services/analytics.dart';
import '../../../../core/theme/app_color_scheme.dart';
import '../../../../core/widgets/gold.dart';
import '../../../offers/presentation/offer_actions.dart';
import '../../../orders/presentation/providers/create_order_provider.dart';
import '../../data/engagement.dart';

const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];
String _date(DateTime d) => '${d.day} ${_months[d.month - 1]}';
String _ordinal(int n) {
  final t = n % 100;
  if (t >= 11 && t <= 13) return '${n}th';
  return '$n${const {1: 'st', 2: 'nd', 3: 'rd'}[n % 10] ?? 'th'}';
}

/// Loyalty stamp card: N delivered orders of ₹min+ within the window earn a
/// free order (a personal coupon worth up to ₹cap). Data from
/// GET /api/rewards/loyalty-card; hidden when the admin turns it off.
class FreeOrderCard extends ConsumerWidget {
  const FreeOrderCard({
    super.key,
    this.margin = const EdgeInsets.symmetric(horizontal: 16),
  });

  /// Outer margin: 16 on its own screen, zero inside an already padded area.
  final EdgeInsets margin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final card = ref.watch(loyaltyCardProvider).valueOrNull;
    if (card == null || (!card.enabled && !card.hasReward)) {
      return const SizedBox.shrink();
    }
    return FreeOrderCardView(card: card, margin: margin);
  }
}

class FreeOrderCardView extends ConsumerWidget {
  const FreeOrderCardView({
    super.key,
    required this.card,
    this.now,
    this.margin = const EdgeInsets.symmetric(horizontal: 16),
  });
  final LoyaltyCardModel card;
  final EdgeInsets margin;
  final DateTime? now;

  void _use(BuildContext context, WidgetRef ref) {
    final code = card.rewardCode!;
    ref.read(createOrderFlowProvider.notifier).setCouponCode(code);
    Analytics().track('coupon_applied', {'code': code, 'source': 'free_order'});
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text('Free order added to your booking'),
          duration: Duration(seconds: 2),
        ),
      );
    openBookingForOffer(context, ref);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final needed = card.ordersNeeded;
    final count = card.count.clamp(0, needed);
    final cap = rupees(card.rewardValue ?? card.rewardCap);
    final today = now ?? DateTime.now();

    final String title;
    final String sub;
    if (card.hasReward) {
      title = 'Your free order is ready';
      sub = 'Worth up to $cap · use by ${_date(card.rewardExpiresAt ?? today)}';
    } else {
      final left = needed - count;
      title = 'Every ${_ordinal(needed + 1)} order free';
      final drop = card.nextDropOff;
      final days = drop == null ? null : drop.difference(today).inDays;
      sub =
          count == 0
              ? 'Order $needed times within ${card.windowDays} days '
                  '(${rupees(card.minOrderAmount)}+ each). '
                  'The next one is free, up to $cap.'
              : '$left more order${left == 1 ? '' : 's'} of '
                  '${rupees(card.minOrderAmount)}+ for a free order'
                  '${days != null && days >= 0 ? ' · first stamp lasts $days more day${days == 1 ? '' : 's'}' : ''}';
    }

    return Semantics(
      label:
          card.hasReward
              ? '$title. $sub'
              : '$title. $count of $needed stamps. $sub',
      child: Container(
        margin: margin,
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        decoration: BoxDecoration(
          color: card.hasReward ? AppColors.primary : c.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: card.hasReward ? AppColors.gold : c.cardBorder,
            width: card.hasReward ? 1.5 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: card.hasReward ? Colors.white : c.textPrimary,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              sub,
              style: TextStyle(
                fontSize: 12.5,
                color:
                    card.hasReward ? const Color(0xFFF2D9B0) : c.textSecondary,
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                for (var i = 0; i < needed; i++) ...[
                  _Stamp(filled: card.hasReward || i < count, index: i + 1),
                  const SizedBox(width: 6),
                ],
                _GiftStamp(ready: card.hasReward),
                const Spacer(),
                if (card.hasReward)
                  FilledButton(
                    onPressed: () => _use(context, ref),
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.gold,
                      foregroundColor: AppColors.goldInk,
                      minimumSize: const Size(44, 44),
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                    ),
                    child: const Text(
                      'USE',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Stamp extends StatelessWidget {
  const _Stamp({required this.filled, required this.index});
  final bool filled;
  final int index;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      width: 30,
      height: 30,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: filled ? AppColors.primary : Colors.transparent,
        border: Border.all(
          color: filled ? AppColors.gold : c.cardBorder,
          width: 1.5,
        ),
      ),
      child:
          filled
              ? const Icon(Icons.check_rounded, size: 17, color: Colors.white)
              : Text(
                '$index',
                style: TextStyle(fontSize: 12, color: c.textSecondary),
              ),
    );
  }
}

class _GiftStamp extends StatelessWidget {
  const _GiftStamp({required this.ready});
  final bool ready;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 34,
      height: 34,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: ready ? AppColors.gold : const Color(0xFFF5EBDC),
        border: Border.all(color: AppColors.gold, width: 1.5),
      ),
      child: Icon(
        Icons.card_giftcard_rounded,
        size: 18,
        color: ready ? AppColors.goldInk : GoldTones.ink,
      ),
    );
  }
}
