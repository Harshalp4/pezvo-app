import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/providers/app_config_provider.dart';
import '../../../home/presentation/providers/home_provider.dart';
import 'package:pezvo_app/core/theme/app_color_scheme.dart';

class _Milestone {
  final int orderCount;
  final String title;
  final String reward;
  final String emoji;

  const _Milestone({
    required this.orderCount,
    required this.title,
    required this.reward,
    required this.emoji,
  });
}

const _defaultEmojis = [
  '\u{1F4E8}',
  '\u{1F69A}',
  '\u{1F389}',
  '\u{1F451}',
  '\u{1F48E}',
  '\u{267E}\u{FE0F}',
];

class OrderMilestonesScreen extends ConsumerWidget {
  const OrderMilestonesScreen({super.key});

  List<_Milestone> _buildMilestones(AppConfigState config) {
    final dbMilestones = config.orderMilestones;
    if (dbMilestones.isNotEmpty) {
      return dbMilestones.asMap().entries.map((e) {
        final map = e.value as Map<String, dynamic>;
        final count = (map['count'] as num?)?.toInt() ?? 0;
        final name = map['name'] as String? ?? '';
        final reward = map['reward'] as String? ?? '';
        final emoji = _defaultEmojis[e.key % _defaultEmojis.length];
        return _Milestone(
          orderCount: count,
          title: '${_ordinal(count)} Order \u{2014} $name!',
          reward: reward,
          emoji: emoji,
        );
      }).toList();
    }
    return const [
      _Milestone(
        orderCount: 1,
        title: '1st Order \u{2014} Welcome!',
        reward: '5% OFF',
        emoji: '\u{1F4E8}',
      ),
      _Milestone(
        orderCount: 3,
        title: '3rd Order \u{2014} Regular!',
        reward: '10% OFF',
        emoji: '\u{1F69A}',
      ),
      _Milestone(
        orderCount: 5,
        title: '5th Order \u{2014} Loyal!',
        reward: '15% OFF',
        emoji: '\u{1F389}',
      ),
      _Milestone(
        orderCount: 10,
        title: '10th Order \u{2014} Super Fan!',
        reward: '20% OFF',
        emoji: '\u{1F451}',
      ),
      _Milestone(
        orderCount: 25,
        title: '25th Order \u{2014} Platinum!',
        reward: 'Free Pickup',
        emoji: '\u{1F48E}',
      ),
      _Milestone(
        orderCount: 50,
        title: '50th Order \u{2014} Legend!',
        reward: '25% OFF',
        emoji: '\u{267E}\u{FE0F}',
      ),
    ];
  }

  static String _ordinal(int n) {
    if (n % 100 >= 11 && n % 100 <= 13) return '${n}th';
    switch (n % 10) {
      case 1:
        return '${n}st';
      case 2:
        return '${n}nd';
      case 3:
        return '${n}rd';
      default:
        return '${n}th';
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watch(appConfigProvider);
    final milestones = _buildMilestones(config);
    final savingsAsync = ref.watch(userSavingsProvider);
    final orderCount = savingsAsync.valueOrNull?.orderCount ?? 0;

    final nextMilestone = milestones.firstWhere(
      (m) => m.orderCount > orderCount,
      orElse: () => milestones.last,
    );
    final ordersToNext = nextMilestone.orderCount - orderCount;

    return Scaffold(
      backgroundColor: context.colors.background,
      appBar: AppBar(
        backgroundColor: context.colors.background,
        elevation: 0,
        scrolledUnderElevation: 1,
        leading: IconButton(
          icon: Icon(
            Icons.arrow_back_rounded,
            color: context.colors.textPrimary,
          ),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          'Order Milestones',
          style: TextStyle(
            fontWeight: FontWeight.w800,
            fontSize: 20,
            color: context.colors.textPrimary,
          ),
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
              itemCount: milestones.length,
              itemBuilder: (context, index) {
                final milestone = milestones[index];
                final isCompleted = orderCount >= milestone.orderCount;
                final isCurrent =
                    !isCompleted &&
                    (index == 0 ||
                        orderCount >= milestones[index - 1].orderCount);
                final isLast = index == milestones.length - 1;

                return _MilestoneItem(
                  milestone: milestone,
                  isCompleted: isCompleted,
                  isCurrent: isCurrent,
                  isLast: isLast,
                  currentOrders: orderCount,
                );
              },
            ),
          ),

          if (ordersToNext > 0)
            Container(
              padding: const EdgeInsets.fromLTRB(20, 14, 14, 14),
              margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              decoration: BoxDecoration(
                color: context.colors.primary,
                borderRadius: BorderRadius.circular(16),
                boxShadow: [
                  BoxShadow(
                    color: context.colors.primary.withOpacity(0.3),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '$ordersToNext order${ordersToNext == 1 ? '' : 's'} to next reward!',
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            fontSize: 15,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Place an order to unlock ${nextMilestone.reward}',
                          style: TextStyle(
                            color: Colors.white.withOpacity(0.7),
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  GestureDetector(
                    onTap: () {
                      Navigator.pop(context);
                      context.push('/order/services');
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 22,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.accent,
                        borderRadius: BorderRadius.circular(24),
                      ),
                      child: const Text(
                        'Order',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),

          SizedBox(height: MediaQuery.of(context).padding.bottom),
        ],
      ),
    );
  }
}

class _MilestoneItem extends StatelessWidget {
  final _Milestone milestone;
  final bool isCompleted;
  final bool isCurrent;
  final bool isLast;
  final int currentOrders;

  const _MilestoneItem({
    required this.milestone,
    required this.isCompleted,
    required this.isCurrent,
    required this.isLast,
    required this.currentOrders,
  });

  @override
  Widget build(BuildContext context) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 48,
            child: Column(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color:
                        isCompleted
                            ? AppColors.green
                            : isCurrent
                            ? AppColors.accent
                            : const Color(0xFFE8E4DF),
                  ),
                  child: Center(
                    child:
                        isCompleted
                            ? const Icon(
                              Icons.check_rounded,
                              color: Colors.white,
                              size: 22,
                            )
                            : Text(
                              '${milestone.orderCount}',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w800,
                                color:
                                    isCurrent
                                        ? Colors.white
                                        : context.colors.textHint,
                              ),
                            ),
                  ),
                ),
                if (!isLast)
                  Expanded(
                    child: Container(
                      width: 2.5,
                      margin: const EdgeInsets.symmetric(vertical: 4),
                      decoration: BoxDecoration(
                        color:
                            isCompleted
                                ? AppColors.green
                                : const Color(0xFFE0DCD7),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: isLast ? 0 : 28),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 4),
                  Text(
                    milestone.title,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color:
                          isCompleted || isCurrent
                              ? context.colors.textPrimary
                              : context.colors.textHint,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    isCompleted
                        ? 'Earned: ${milestone.reward} ${milestone.emoji}'
                        : 'Unlock: ${milestone.reward} ${milestone.emoji}',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight:
                          isCompleted ? FontWeight.w600 : FontWeight.w400,
                      color:
                          isCompleted
                              ? AppColors.green
                              : isCurrent
                              ? context.colors.textSecondary
                              : context.colors.textHint,
                    ),
                  ),
                  if (isCurrent) ...[
                    const SizedBox(height: 10),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: currentOrders / milestone.orderCount,
                        minHeight: 6,
                        backgroundColor: const Color(0xFFE8E4DF),
                        valueColor: const AlwaysStoppedAnimation<Color>(
                          AppColors.accent,
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '$currentOrders of ${milestone.orderCount} orders completed',
                      style: TextStyle(
                        fontSize: 11,
                        color: context.colors.textHint,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
