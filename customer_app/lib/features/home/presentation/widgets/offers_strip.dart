import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_text_styles.dart';
import '../../../../core/providers/app_config_provider.dart';
import 'package:pezvo_app/core/theme/app_color_scheme.dart';

class OffersStrip extends ConsumerWidget {
  const OffersStrip({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watch(appConfigProvider);
    final deals = config.flashDeals;
    final hasActiveDeal = deals.any((d) {
      final map = d as Map<String, dynamic>;
      return map['is_active'] == true || map['is_active'] == 'true';
    });

    // Hide entire section if no active deals
    if (!hasActiveDeal) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              Text(
                'Offers for you',
                style: AppTextStyles.heading3.copyWith(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              GestureDetector(
                onTap: () => context.push('/order/services'),
                child: Row(
                  children: [
                    Text(
                      'See All',
                      style: AppTextStyles.bodySmall.copyWith(
                        color: context.colors.brandBlue,
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(width: 2),
                    Icon(
                      Icons.arrow_forward_rounded,
                      size: 13,
                      color: context.colors.brandBlue,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        _FlashDealCard(),
        const SizedBox(height: 10),
        _StudentOfferCard(),
      ],
    );
  }
}

class _FlashDealCard extends ConsumerStatefulWidget {
  @override
  ConsumerState<_FlashDealCard> createState() => _FlashDealCardState();
}

class _FlashDealCardState extends ConsumerState<_FlashDealCard> {
  late Duration _remaining;
  Timer? _timer;
  bool _copied = false;

  String _dealTitle = '30% off dry clean';
  String _dealCode = 'FLASH30';
  String _dealDiscount = '30%';
  int _durationHours = 2;

  @override
  void initState() {
    super.initState();
    _loadDeal();
  }

  void _loadDeal() {
    final config = ref.read(appConfigProvider);
    final deals = config.flashDeals;
    if (deals.isNotEmpty) {
      // Find first active deal
      for (final item in deals) {
        final map = item as Map<String, dynamic>;
        final isActive = map['is_active'] == true || map['is_active'] == 'true';
        if (isActive) {
          _dealTitle = map['title'] as String? ?? _dealTitle;
          _dealCode = map['code'] as String? ?? _dealCode;
          _dealDiscount = map['discount'] as String? ?? _dealDiscount;
          _durationHours =
              (map['duration_hours'] as num?)?.toInt() ?? _durationHours;
          break;
        }
      }
    }

    final now = DateTime.now();
    final end = DateTime(
      now.year,
      now.month,
      now.day,
      now.hour + _durationHours,
      now.minute + 14,
    );
    _remaining = end.difference(now);
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {
        if (_remaining.inSeconds > 0) {
          _remaining = _remaining - const Duration(seconds: 1);
        } else {
          _timer?.cancel();
        }
      });
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  String get _countdownText {
    final h = _remaining.inHours;
    final m = _remaining.inMinutes.remainder(60);
    final s = _remaining.inSeconds.remainder(60);
    if (h > 0) {
      return '${h}h ${m.toString().padLeft(2, '0')}m';
    }
    return '${m.toString().padLeft(2, '0')}m ${s.toString().padLeft(2, '0')}s';
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => context.push('/order/services'),
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 16),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: context.colors.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: AppColors.amber.withOpacity(0.3),
            width: 0.8,
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.amber.withOpacity(0.2),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: const Text(
                      '\u{26A1} FLASH DEAL',
                      style: TextStyle(
                        fontSize: 9,
                        fontWeight: FontWeight.w700,
                        color: AppColors.amber,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _dealTitle,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: context.colors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      const Icon(
                        Icons.timer_outlined,
                        size: 11,
                        color: AppColors.amber,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        'Ends in $_countdownText',
                        style: const TextStyle(
                          fontSize: 11,
                          color: AppColors.amber,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  GestureDetector(
                    onTap: () {
                      Clipboard.setData(ClipboardData(text: _dealCode));
                      setState(() => _copied = true);
                      Future.delayed(
                        const Duration(seconds: 2),
                        () => mounted ? setState(() => _copied = false) : null,
                      );
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: context.colors.surfaceLight,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: AppColors.amber.withOpacity(0.4),
                          width: 0.8,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            _dealCode,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color:
                                  _copied ? AppColors.green : AppColors.amber,
                              letterSpacing: 1.5,
                            ),
                          ),
                          const SizedBox(width: 5),
                          Icon(
                            _copied ? Icons.check_rounded : Icons.copy_rounded,
                            size: 12,
                            color: _copied ? AppColors.green : AppColors.amber,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Column(
              children: [
                Text(
                  _dealDiscount,
                  style: const TextStyle(
                    fontSize: 36,
                    fontWeight: FontWeight.w900,
                    color: AppColors.amber,
                    height: 1,
                  ),
                ),
                const Text(
                  'OFF',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: AppColors.amber,
                    letterSpacing: 1,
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

class _StudentOfferCard extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final discountPct = ref.watch(appConfigProvider).studentDiscountPercent;
    return GestureDetector(
      onTap: () => context.push('/profile/student-verify'),
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 16),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: context.colors.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: AppColors.green.withOpacity(0.3),
            width: 0.8,
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.green.withOpacity(0.15),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: const Text(
                      '\u{1F393} STUDENT',
                      style: TextStyle(
                        fontSize: 9,
                        fontWeight: FontWeight.w700,
                        color: AppColors.green,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '$discountPct% off every order',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: context.colors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    'Verify college ID once',
                    style: AppTextStyles.bodySmall.copyWith(
                      fontSize: 11,
                      color: context.colors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: AppColors.green.withOpacity(0.15),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: AppColors.green.withOpacity(0.4),
                  width: 0.8,
                ),
              ),
              child: Row(
                children: [
                  const Text(
                    'Verify now',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppColors.green,
                    ),
                  ),
                  const SizedBox(width: 4),
                  const Icon(
                    Icons.arrow_forward_rounded,
                    size: 13,
                    color: AppColors.green,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
