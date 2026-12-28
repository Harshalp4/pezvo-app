import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/constants/app_colors.dart';
import '../providers/rewards_provider.dart';
import '../../data/engagement.dart';
import 'package:pezvo_app/core/providers/app_config_provider.dart';
import 'package:pezvo_app/core/theme/app_color_scheme.dart';

class DailyStreakCard extends ConsumerStatefulWidget {
  const DailyStreakCard({super.key});

  @override
  ConsumerState<DailyStreakCard> createState() => _DailyStreakCardState();
}

class _DailyStreakCardState extends ConsumerState<DailyStreakCard> {
  bool _isChecking = false;

  /// ₹ for day 1..7: from the streak API, else admin config
  /// (streak_rewards_rupees). After the last day the last amount repeats.
  List<int> _dayRewards(List<int> fromApi) {
    final list =
        fromApi.isNotEmpty
            ? fromApi
            : ref.watch(appConfigProvider).streakRewardsRupees;
    if (list.isEmpty) return List.filled(7, 0);
    return [for (var i = 0; i < 7; i++) i < list.length ? list[i] : list.last];
  }

  Future<void> _checkIn() async {
    if (_isChecking) return;
    setState(() => _isChecking = true);

    final repo = ref.read(rewardsRepositoryProvider);
    final response = await repo.checkIn();

    if (!mounted) return;

    if (response.isSuccess && response.data != null) {
      HapticFeedback.mediumImpact();
      ref.invalidate(streakProvider);
      ref.invalidate(rewardsHubProvider);
      ref.invalidate(walletProvider);
      ref.invalidate(rewardsSummaryProvider);

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(response.data!.message),
          backgroundColor: AppColors.green,
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(response.errorMessage),
          backgroundColor: AppColors.red,
        ),
      );
    }

    if (mounted) setState(() => _isChecking = false);
  }

  @override
  Widget build(BuildContext context) {
    final streakAsync = ref.watch(streakProvider);
    final streak = streakAsync.valueOrNull;

    final currentDay = streak?.currentStreak ?? 0;
    final checkedInToday = streak?.checkedInToday ?? false;
    final rewards = _dayRewards(streak?.rewardsRupees ?? const []);

    return GestureDetector(
      onTap: !checkedInToday && !_isChecking ? _checkIn : null,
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
            // Header row
            Row(
              children: [
                const Text('\u{1F525}', style: TextStyle(fontSize: 20)),
                const SizedBox(width: 8),
                Text(
                  'Daily Streak',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 17,
                    color: context.colors.textPrimary,
                  ),
                ),
                const Spacer(),
                if (currentDay > 0)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFECFDF5),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: AppColors.green.withOpacity(0.3),
                      ),
                    ),
                    child: Text(
                      '$currentDay Day Streak!',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: AppColors.green,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 18),

            // Day circles row
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: List.generate(7, (i) {
                final isCompleted =
                    checkedInToday ? i < currentDay : i < currentDay;
                final isToday =
                    checkedInToday ? i == currentDay - 1 : i == currentDay;
                final isFuture =
                    checkedInToday ? i >= currentDay : i > currentDay;

                return _DayCircle(
                  dayName: 'Day ${i + 1}',
                  reward: rewards[i],
                  isCompleted: isCompleted && !(isToday && checkedInToday),
                  isToday: isToday,
                  isTodayChecked: isToday && checkedInToday,
                  isFuture: isFuture,
                  isLastDay: i == 6,
                );
              }),
            ),
          ],
        ),
      ),
    );
  }
}

class _DayCircle extends StatelessWidget {
  final String dayName;
  final int reward;
  final bool isCompleted;
  final bool isToday;
  final bool isTodayChecked;
  final bool isFuture;
  final bool isLastDay;

  const _DayCircle({
    required this.dayName,
    required this.reward,
    required this.isCompleted,
    required this.isToday,
    required this.isTodayChecked,
    required this.isFuture,
    required this.isLastDay,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        // Circle with icon
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color:
                isCompleted || isTodayChecked
                    ? AppColors.gold.withValues(alpha: .18)
                    : isToday && !isTodayChecked
                    ? context.colors.primary
                    : context.colors.surfaceLight,
            border:
                isToday && !isTodayChecked
                    ? null
                    : Border.all(
                      color:
                          isCompleted || isTodayChecked
                              ? AppColors.gold
                              : context.colors.border,
                      width: 1.5,
                    ),
          ),
          child: Center(child: _buildIcon()),
        ),
        const SizedBox(height: 4),
        // Day name
        Text(
          dayName,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color:
                isCompleted || isTodayChecked
                    ? context.colors.textPrimary
                    : isToday
                    ? context.colors.primary
                    : context.colors.textHint,
          ),
        ),
        // Reward amount
        Text(
          '+₹$reward',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color:
                isCompleted || isTodayChecked
                    ? AppColors.green
                    : isToday && !isTodayChecked
                    ? context.colors.primary
                    : context.colors.textHint,
          ),
        ),
      ],
    );
  }

  Widget _buildIcon() {
    if (isCompleted || isTodayChecked) {
      // Green checkmark
      return const Icon(Icons.check_rounded, color: AppColors.green, size: 22);
    }
    if (isToday && !isTodayChecked) {
      // Gift icon for today
      return const Text('\u{1F381}', style: TextStyle(fontSize: 18));
    }
    if (isLastDay && isFuture) {
      // Party popper for last day
      return const Text('\u{1F389}', style: TextStyle(fontSize: 16));
    }
    if (isFuture) {
      // Lock icon
      return const Text('\u{1F512}', style: TextStyle(fontSize: 14));
    }
    return const Text('\u{1F512}', style: TextStyle(fontSize: 14));
  }
}
