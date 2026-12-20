// "Alarm sound" on the Account screen, next to Test alarm: quiet hours for
// this device (follow the shop's, or set your own) and quick "silence"
// buttons. During quiet time alerts still show with full details, they just
// don't ring. Saved on the phone (shared_preferences) so it works with the
// app closed.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pezvo_operations/core/constants/app_colors.dart';
import 'package:pezvo_operations/core/services/alarm_quiet_hours.dart';

class AlarmSoundCard extends ConsumerStatefulWidget {
  const AlarmSoundCard({super.key});

  @override
  ConsumerState<AlarmSoundCard> createState() => _AlarmSoundCardState();
}

class _AlarmSoundCardState extends ConsumerState<AlarmSoundCard> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    // Keep "silenced until…" fresh while the screen is open.
    _tick = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _pickTime(String current, Future<void> Function(String) save) async {
    final m = AlarmQuietHours.parseMinutes(current) ?? 22 * 60;
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: m ~/ 60, minute: m % 60),
    );
    if (picked == null) return;
    String two(int n) => n.toString().padLeft(2, '0');
    await save('${two(picked.hour)}:${two(picked.minute)}');
  }

  Widget _timeButton(String label, String value, Future<void> Function(String) save, bool enabled) {
    return Expanded(
      child: SizedBox(
        height: 48,
        child: OutlinedButton(
          onPressed: enabled ? () => _pickTime(value, save) : null,
          child: Text('$label ${AlarmQuietHours.clockOf(value)}'),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final st = ref.watch(alarmQuietProvider);
    final n = ref.read(alarmQuietProvider.notifier);
    final now = DateTime.now();
    final shop = st.shop;
    final dev = st.device;
    final silenced = st.silencedUntil(now);
    final active = AlarmQuietHours.activeQuiet(now: now, shop: shop, device: dev);

    final shopText = shop.enabled
        ? 'Shop quiet hours: ${AlarmQuietHours.clockOf(shop.start)} to ${AlarmQuietHours.clockOf(shop.end)}'
        : 'The shop has no quiet hours set.';
    final urgentText = shop.allowUrgent
        ? 'Urgent and Express pickups still ring.'
        : 'Nothing rings in quiet time, not even urgent pickups.';

    String status;
    if (silenced != null) {
      status = 'Alarm silenced until ${AlarmQuietHours.clock(silenced)}.';
    } else if (active != null) {
      status = 'Quiet now, until ${AlarmQuietHours.clock(active.until)}.';
    } else {
      status = 'Alarm is on.';
    }

    return Container(
      key: const ValueKey('alarm-sound-card'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Alarm sound',
              style: TextStyle(color: AppColors.textPrimary, fontSize: 16, fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text(
            'In quiet time you still get every alert with full details. It just doesn\'t ring. $urgentText',
            style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
          ),
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: (active == null ? AppColors.green : AppColors.amber).withValues(alpha: .10),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              children: [
                Icon(active == null ? Icons.notifications_active_outlined : Icons.notifications_off_outlined,
                    size: 20, color: active == null ? AppColors.green : AppColors.amber),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(status,
                      style: TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.w600)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          SwitchListTile(
            key: const ValueKey('alarm-follow-shop'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Follow shop quiet hours'),
            subtitle: Text(dev.ownEnabled ? '$shopText\n(Your own hours are used instead.)' : shopText),
            value: dev.followShop,
            onChanged: dev.ownEnabled ? null : (v) => n.setFollowShop(v),
          ),
          SwitchListTile(
            key: const ValueKey('alarm-own-hours'),
            contentPadding: EdgeInsets.zero,
            title: const Text('My own quiet hours'),
            subtitle: const Text('Only on this phone. Used instead of the shop\'s hours.'),
            value: dev.ownEnabled,
            onChanged: (v) => n.setOwnEnabled(v),
          ),
          if (dev.ownEnabled) ...[
            Row(
              children: [
                _timeButton('From', dev.ownStart, n.setOwnStart, true),
                const SizedBox(width: 8),
                _timeButton('Until', dev.ownEnd, n.setOwnEnd, true),
              ],
            ),
            const SizedBox(height: 8),
          ],
          const Divider(height: 20),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              SizedBox(
                height: 44,
                child: OutlinedButton.icon(
                  key: const ValueKey('silence-1h'),
                  onPressed: () => n.silenceFor(const Duration(hours: 1)),
                  icon: const Icon(Icons.timer_outlined, size: 18),
                  label: const Text('Silence for 1 hour'),
                ),
              ),
              SizedBox(
                height: 44,
                child: OutlinedButton.icon(
                  key: const ValueKey('silence-morning'),
                  onPressed: () => n.silenceUntilMorning(),
                  icon: const Icon(Icons.bedtime_outlined, size: 18),
                  label: const Text('Until tomorrow 7 AM'),
                ),
              ),
              if (silenced != null)
                SizedBox(
                  height: 44,
                  child: FilledButton.icon(
                    key: const ValueKey('alarm-back-on'),
                    onPressed: () => n.turnAlarmBackOn(),
                    icon: const Icon(Icons.notifications_active_outlined, size: 18),
                    label: const Text('Turn alarm back on'),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'The Test alarm buttons always ring, even in quiet time.',
            style: TextStyle(color: AppColors.textSecondary, fontSize: 12.5),
          ),
        ],
      ),
    );
  }
}

/// Home-screen banner while alerts are silent on this phone:
/// "Alarm silenced until 7:00 AM · Turn on" (or quiet hours).
class AlarmSilencedBanner extends ConsumerStatefulWidget {
  const AlarmSilencedBanner({super.key, this.margin = const EdgeInsets.fromLTRB(16, 12, 16, 4)});
  final EdgeInsetsGeometry margin;

  @override
  ConsumerState<AlarmSilencedBanner> createState() => _AlarmSilencedBannerState();
}

class _AlarmSilencedBannerState extends ConsumerState<AlarmSilencedBanner> with WidgetsBindingObserver {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _tick = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) ref.read(alarmQuietProvider.notifier).load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final st = ref.watch(alarmQuietProvider);
    final active = AlarmQuietHours.activeQuiet(now: DateTime.now(), shop: st.shop, device: st.device);
    if (active == null) return const SizedBox.shrink();
    final manual = active.reason == QuietReason.silencedManually;
    final text = manual
        ? 'Alarm silenced until ${AlarmQuietHours.clock(active.until)}'
        : 'Quiet hours until ${AlarmQuietHours.clock(active.until)}. Alerts won\'t ring.';
    return Container(
      key: const ValueKey('alarm-silenced-banner'),
      margin: widget.margin,
      padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
      decoration: BoxDecoration(
        color: AppColors.amber.withValues(alpha: .12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.amber.withValues(alpha: .5)),
      ),
      child: Row(
        children: [
          const Icon(Icons.notifications_off_outlined, color: AppColors.amber),
          const SizedBox(width: 10),
          Expanded(
            child: Text(text,
                style: TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.w600, fontSize: 13.5)),
          ),
          if (manual)
            SizedBox(
              height: 44,
              child: TextButton(
                key: const ValueKey('banner-turn-on'),
                onPressed: () => ref.read(alarmQuietProvider.notifier).turnAlarmBackOn(),
                child: const Text('Turn on'),
              ),
            ),
        ],
      ),
    );
  }
}
