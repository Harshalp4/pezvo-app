import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:pezvo_operations/core/constants/app_colors.dart';
import 'package:pezvo_operations/core/services/alarm_check_reminder.dart';
import 'package:pezvo_operations/features/auth/presentation/widgets/alarm_sound_card.dart';

/// Small card at the top of the rider / shop / operator home: once a day,
/// "Check today's alarm — takes 10 seconds". Test now opens the Test alarm
/// section on Account; it disappears after a test or Done.
class DailyAlarmCheckCard extends ConsumerStatefulWidget {
  const DailyAlarmCheckCard({
    super.key,
    required this.accountRoute,
    this.margin = const EdgeInsets.fromLTRB(16, 12, 16, 4),
  });

  final EdgeInsetsGeometry margin;

  /// e.g. /rider/account, /facility/account, /operator/account.
  final String accountRoute;

  @override
  ConsumerState<DailyAlarmCheckCard> createState() => _DailyAlarmCheckCardState();
}

class _DailyAlarmCheckCardState extends ConsumerState<DailyAlarmCheckCard>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // App left open overnight: show the card again on a new day.
    if (state == AppLifecycleState.resumed) {
      ref.read(alarmCheckReminderProvider.notifier).refresh();
    }
  }

  @override
  Widget build(BuildContext context) {
    // "Alarm silenced until 7:00 AM · Turn on" sits on the same home spot.
    final banner = AlarmSilencedBanner(margin: widget.margin);
    if (!ref.watch(alarmCheckReminderProvider)) return banner;
    return Column(mainAxisSize: MainAxisSize.min, children: [banner, _checkCard()]);
  }

  Widget _checkCard() {
    return Container(
      key: const ValueKey('daily-alarm-check'),
      margin: widget.margin,
      padding: const EdgeInsets.fromLTRB(14, 12, 10, 10),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF7E6),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFF5C26B)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.alarm_on_rounded, color: Color(0xFFB45309)),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  "Check today's alarm — takes 10 seconds",
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w700,
                    fontSize: 14.5,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Padding(
            padding: const EdgeInsets.only(left: 34),
            child: Text(
              'So you never miss a new job or an alert.',
              style: TextStyle(color: AppColors.textSecondary, fontSize: 12.5),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              SizedBox(
                height: 44,
                child: TextButton(
                  key: const ValueKey('alarm-check-done'),
                  onPressed: () => ref.read(alarmCheckReminderProvider.notifier).markDone(),
                  child: const Text('Done'),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                height: 44,
                child: FilledButton.icon(
                  key: const ValueKey('alarm-check-test'),
                  onPressed: () {
                    final to = '${widget.accountRoute}?section=alarm';
                    // Rider/shop Account is a bottom-nav tab (switch to it);
                    // the operator's is a plain page (push, so Back works).
                    if (widget.accountRoute.startsWith('/operator')) {
                      context.push(to);
                    } else {
                      context.go(to);
                    }
                  },
                  icon: const Icon(Icons.notifications_active_outlined, size: 18),
                  label: const Text('Test now'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
