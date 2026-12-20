import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Daily "Check today's alarm" reminder. Shown on the home screen on the
/// first open of each (local) day until the alarm is tested on this device
/// ("Ring on this device" or a server test that was sent) or staff tap Done.
/// The date is stored per device in shared_preferences.
class AlarmCheckReminder {
  AlarmCheckReminder._();

  static const prefsKey = 'alarm_check_done_date';

  /// Local calendar day as yyyy-MM-dd.
  static String dayKey(DateTime now) {
    final d = now.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${d.year}-${two(d.month)}-${two(d.day)}';
  }

  /// True when today's check hasn't been done yet.
  static bool shouldShow({String? lastDoneDay, required DateTime now}) =>
      (lastDoneDay ?? '').trim() != dayKey(now);
}

class AlarmCheckReminderNotifier extends StateNotifier<bool> {
  AlarmCheckReminderNotifier({DateTime Function()? clock})
      : _clock = clock ?? DateTime.now,
        super(false) {
    refresh();
  }

  final DateTime Function() _clock;
  // Bumped by markDone so a read that started earlier can't show it again.
  int _gen = 0;

  /// Re-read the stored day (call on resume so a new day shows the card again).
  Future<void> refresh() async {
    final gen = _gen;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (gen != _gen) return;
      final show = AlarmCheckReminder.shouldShow(
        lastDoneDay: prefs.getString(AlarmCheckReminder.prefsKey),
        now: _clock(),
      );
      if (mounted) state = show;
    } catch (_) {
      // Storage trouble must never block the home screen.
      if (mounted) state = false;
    }
  }

  /// Tested or dismissed for today.
  Future<void> markDone() async {
    _gen++;
    if (mounted) state = false;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(AlarmCheckReminder.prefsKey, AlarmCheckReminder.dayKey(_clock()));
    } catch (_) {}
  }
}

/// True while today's alarm-check card should be shown.
final alarmCheckReminderProvider =
    StateNotifierProvider<AlarmCheckReminderNotifier, bool>((ref) => AlarmCheckReminderNotifier());
