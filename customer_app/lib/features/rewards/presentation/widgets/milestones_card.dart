import 'package:pezvo_app/core/widgets/gold.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/providers/app_config_provider.dart';
import '../../../home/presentation/providers/home_provider.dart';
import '../screens/order_milestones_screen.dart';
import 'package:pezvo_app/core/theme/app_color_scheme.dart';

class MilestonesCard extends ConsumerWidget {
  const MilestonesCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watch(appConfigProvider);
    final dbMilestones = config.orderMilestones;
    final savingsAsync = ref.watch(userSavingsProvider);
    final orderCount = savingsAsync.valueOrNull?.orderCount ?? 0;

    // Parse milestones from config or use defaults
    final milestones = <int>[];
    final milestoneNames = <String>[];
    if (dbMilestones.isNotEmpty) {
      for (final item in dbMilestones) {
        final map = item as Map<String, dynamic>;
        milestones.add((map['count'] as num?)?.toInt() ?? 0);
        milestoneNames.add(map['name'] as String? ?? '');
      }
    } else {
      milestones.addAll([1, 3, 5, 10, 25, 50]);
      milestoneNames.addAll([
        'Welcome',
        'Regular',
        'Loyal',
        'Super Fan',
        'Platinum',
        'Legend',
      ]);
    }

    // Find next milestone index
    var nextIdx = milestones.indexWhere((m) => m > orderCount);
    if (nextIdx == -1) nextIdx = milestones.length;
    final ordersToNext =
        nextIdx < milestones.length ? milestones[nextIdx] - orderCount : 0;

    return GestureDetector(
      onTap:
          () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const OrderMilestonesScreen()),
          ),
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 16),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: context.colors.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: context.colors.cardBorder),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.04),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.emoji_events_outlined,
                  size: 22,
                  color: GoldTones.text(context),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Order Milestones',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 16,
                      color: context.colors.textPrimary,
                    ),
                  ),
                ),
                Icon(
                  Icons.chevron_right_rounded,
                  color: context.colors.textHint,
                  size: 22,
                ),
              ],
            ),
            const SizedBox(height: 14),

            // Progress dots
            Row(
              children: List.generate(milestones.length, (i) {
                final isCompleted = orderCount >= milestones[i];
                final isCurrent = i == nextIdx;
                return Expanded(
                  child: Row(
                    children: [
                      Container(
                        width: 28,
                        height: 28,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color:
                              isCompleted
                                  ? AppColors.gold
                                  : isCurrent
                                  ? context.colors.primary
                                  : context.colors.border,
                        ),
                        child: Center(
                          child:
                              isCompleted
                                  ? const Icon(
                                    Icons.check_rounded,
                                    color: Colors.white,
                                    size: 16,
                                  )
                                  : Text(
                                    '${milestones[i]}',
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                      color:
                                          isCurrent
                                              ? Colors.white
                                              : context.colors.textHint,
                                    ),
                                  ),
                        ),
                      ),
                      if (i < milestones.length - 1)
                        Expanded(
                          child: Container(
                            height: 2,
                            color:
                                isCompleted
                                    ? AppColors.gold
                                    : context.colors.border,
                          ),
                        ),
                    ],
                  ),
                );
              }),
            ),
            const SizedBox(height: 10),

            // Next milestone text
            if (ordersToNext > 0)
              Text(
                '$ordersToNext more order${ordersToNext == 1 ? '' : 's'} to "${milestoneNames[nextIdx]}" reward',
                style: TextStyle(
                  fontSize: 12,
                  color: context.colors.textSecondary,
                ),
              )
            else
              const Text(
                'All milestones completed! You\'re a legend!',
                style: TextStyle(
                  fontSize: 12,
                  color: AppColors.green,
                  fontWeight: FontWeight.w600,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
