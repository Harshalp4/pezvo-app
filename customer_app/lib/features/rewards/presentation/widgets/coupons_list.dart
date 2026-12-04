import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/constants/app_colors.dart';
import '../providers/rewards_provider.dart';
import '../../domain/models/rewards_models.dart';
import 'package:pezvo_app/core/theme/app_color_scheme.dart';

class CouponsList extends ConsumerWidget {
  const CouponsList({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final couponsAsync = ref.watch(couponsProvider);
    final coupons = couponsAsync.valueOrNull ?? [];

    if (coupons.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              Text('\u{1F3F7}\u{FE0F}', style: TextStyle(fontSize: 18)),
              SizedBox(width: 8),
              Text(
                'Your Coupons',
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 16,
                  color: context.colors.textPrimary,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        ...coupons.map((c) => _CouponTile(coupon: c)),
      ],
    );
  }
}

class _CouponTile extends StatelessWidget {
  final CouponModel coupon;
  const _CouponTile({required this.coupon});

  @override
  Widget build(BuildContext context) {
    final expiresIn = coupon.expiresAt.difference(DateTime.now());
    final expiryText =
        expiresIn.inHours < 24
            ? '${expiresIn.inHours}h left'
            : '${expiresIn.inDays}d left';

    final isUrgent = expiresIn.inHours < 12;

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color:
              isUrgent
                  ? AppColors.red.withOpacity(0.3)
                  : context.colors.cardBorder,
        ),
      ),
      child: Row(
        children: [
          // Left colored strip
          Container(
            width: 60,
            padding: const EdgeInsets.symmetric(vertical: 16),
            decoration: BoxDecoration(
              color: _sourceColor(coupon.source).withOpacity(0.1),
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(12),
                bottomLeft: Radius.circular(12),
              ),
            ),
            child: Center(
              child: Icon(
                _sourceIcon(coupon.source),
                size: 24,
                color: _sourceColor(coupon.source),
              ),
            ),
          ),
          // Details
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    coupon.displayValue,
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                      color: context.colors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  if (coupon.minOrderAmount > 0)
                    Text(
                      'Min order \u{20B9}${coupon.minOrderAmount.toInt()}',
                      style: TextStyle(
                        fontSize: 11,
                        color: context.colors.textSecondary,
                      ),
                    ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Icon(
                        Icons.timer_outlined,
                        size: 12,
                        color:
                            isUrgent ? AppColors.red : context.colors.textHint,
                      ),
                      const SizedBox(width: 3),
                      Text(
                        expiryText,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color:
                              isUrgent
                                  ? AppColors.red
                                  : context.colors.textHint,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          // Code + copy
          GestureDetector(
            onTap: () {
              Clipboard.setData(ClipboardData(text: coupon.code));
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Coupon code copied!'),
                  duration: Duration(seconds: 1),
                ),
              );
            },
            child: Container(
              margin: const EdgeInsets.only(right: 12),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                border: Border.all(
                  color: context.colors.primary.withOpacity(0.3),
                  style: BorderStyle.solid,
                ),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    coupon.code,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: context.colors.primary,
                      letterSpacing: 1,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(Icons.copy, size: 12, color: context.colors.primary),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Color _sourceColor(String source) {
    switch (source) {
      case 'spin':
        return AppColors.primary;
      case 'scratch':
        return AppColors.gold;
      case 'streak':
        return AppColors.accent;
      default:
        return AppColors.primary;
    }
  }

  IconData _sourceIcon(String source) {
    switch (source) {
      case 'spin':
        return Icons.casino_outlined;
      case 'scratch':
        return Icons.auto_awesome_rounded;
      case 'streak':
        return Icons.local_fire_department_outlined;
      case 'passport':
        return Icons.workspace_premium_outlined;
      default:
        return Icons.card_giftcard_rounded;
    }
  }
}
