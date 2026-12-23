import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:pezvo_operations/core/services/app_update_gate.dart';

/// Alarm quiet hours: times when job alerts still show (with full details)
/// but do NOT ring, vibrate or take over the screen.
///
/// Two sources:
///   • Shop-wide (admin Settings): alarm_quiet_enabled / _start / _end /
///     _allow_urgent, read from /api/config and cached in shared_preferences
///     so the background FCM isolate can use them with the app closed.
///   • This device (Account → Alarm sound): follow the shop hours (default),
///     or "My own quiet hours" (overrides the shop's), plus "Silence for
///     1 hour" / "Until tomorrow 7 AM".
/// Urgent / Express jobs still ring when the shop allows it (default yes).
/// The Test alarm buttons always ring.

/// Shop-wide quiet hours from the server config.
class ShopQuietHours {
  final bool enabled;
  final String start;
  final String end;
  final bool allowUrgent;
  const ShopQuietHours({
    this.enabled = false,
    this.start = '22:00',
    this.end = '07:00',
    this.allowUrgent = true,
  });

  static bool _bool(String? v, bool def) {
    final s = (v ?? '').trim().toLowerCase();
    if (s.isEmpty) return def;
    return s == 'true' || s == '1' || s == 'yes' || s == 'on';
  }

  static String _time(String? v, String def) =>
      AlarmQuietHours.parseMinutes(v) == null ? def : v!.trim();

  factory ShopQuietHours.fromConfig(Map<String, String> cfg) => ShopQuietHours(
        enabled: _bool(cfg['alarm_quiet_enabled'], false),
        start: _time(cfg['alarm_quiet_start'], '22:00'),
        end: _time(cfg['alarm_quiet_end'], '07:00'),
        allowUrgent: _bool(cfg['alarm_quiet_allow_urgent'], true),
      );
}

/// This device's own choices.
class DeviceQuietPrefs {
  final bool followShop;
  final bool ownEnabled;
  final String ownStart;
  final String ownEnd;
  final DateTime? silencedUntil;
  const DeviceQuietPrefs({
    this.followShop = true,
    this.ownEnabled = false,
    this.ownStart = '22:00',
    this.ownEnd = '07:00',
    this.silencedUntil,
  });

  DeviceQuietPrefs copyWith({
    bool? followShop,
    bool? ownEnabled,
    String? ownStart,
    String? ownEnd,
    DateTime? silencedUntil,
    bool clearSilence = false,
  }) =>
      DeviceQuietPrefs(
        followShop: followShop ?? this.followShop,
        ownEnabled: ownEnabled ?? this.ownEnabled,
        ownStart: ownStart ?? this.ownStart,
        ownEnd: ownEnd ?? this.ownEnd,
        silencedUntil: clearSilence ? null : (silencedUntil ?? this.silencedUntil),
      );
}

/// Why an alert rings or stays silent (shown nowhere yet; handy for tests/logs).
enum QuietReason { ring, test, urgentAllowed, silencedManually, ownQuietHours, shopQuietHours }

class QuietDecision {
  final bool ring;
  final QuietReason reason;
  const QuietDecision(this.ring, this.reason);
  @override
  String toString() => 'QuietDecision($ring, $reason)';
}

class AlarmQuietHours {
  AlarmQuietHours._();

  /// "22:00" / "7:30" → minutes after midnight; null when unreadable.
  static int? parseMinutes(String? hhmm) {
    final m = RegExp(r'^\s*(\d{1,2}):(\d{2})\s*$').firstMatch(hhmm ?? '');
    if (m == null) return null;
    final h = int.parse(m.group(1)!);
    final min = int.parse(m.group(2)!);
    if (h > 23 || min > 59) return null;
    return h * 60 + min;
  }

  /// Is [now] inside start→end? Handles overnight ranges (22:00→07:00).
  /// Start is inside, end is not. Equal or unreadable times = never quiet.
  static bool inRange(DateTime now, String start, String end) {
    final s = parseMinutes(start);
    final e = parseMinutes(end);
    if (s == null || e == null || s == e) return false;
    final t = now.hour * 60 + now.minute;
    return s < e ? (t >= s && t < e) : (t >= s || t < e);
  }

  /// The one rule: should this alert ring now?
  ///   1. Test alarms always ring.
  ///   2. Quiet = silenced manually (until a time), or inside this device's
  ///      own quiet hours (when on; they replace the shop's), or inside the
  ///      shop's quiet hours (when on and this device follows them).
  ///   3. When quiet, urgent / Express still rings if the shop allows it.
  static QuietDecision decide({
    required DateTime now,
    required ShopQuietHours shop,
    required DeviceQuietPrefs device,
    required bool urgent,
    bool isTest = false,
  }) {
    if (isTest) return const QuietDecision(true, QuietReason.test);
    QuietReason? quiet;
    final until = device.silencedUntil;
    if (until != null && now.isBefore(until)) {
      quiet = QuietReason.silencedManually;
    } else if (device.ownEnabled) {
      if (inRange(now, device.ownStart, device.ownEnd)) quiet = QuietReason.ownQuietHours;
    } else if (device.followShop && shop.enabled) {
      if (inRange(now, shop.start, shop.end)) quiet = QuietReason.shopQuietHours;
    }
    if (quiet == null) return const QuietDecision(true, QuietReason.ring);
    if (urgent && shop.allowUrgent) return const QuietDecision(true, QuietReason.urgentAllowed);
    return QuietDecision(false, quiet);
  }

  /// The quiet period [now] is in (manual silence, own or shop hours) and
  /// when it ends; null when alerts ring normally. For the home banner.
  static ({QuietReason reason, DateTime until})? activeQuiet({
    required DateTime now,
    required ShopQuietHours shop,
    required DeviceQuietPrefs device,
  }) {
    final d = decide(now: now, shop: shop, device: device, urgent: false);
    if (d.ring) return null;
    if (d.reason == QuietReason.silencedManually) {
      return (reason: d.reason, until: device.silencedUntil!);
    }
    final end = d.reason == QuietReason.ownQuietHours ? device.ownEnd : shop.end;
    final m = parseMinutes(end) ?? 0;
    var until = DateTime(now.year, now.month, now.day, m ~/ 60, m % 60);
    if (!until.isAfter(now)) until = DateTime(now.year, now.month, now.day + 1, m ~/ 60, m % 60);
    return (reason: d.reason, until: until);
  }

  /// "Until tomorrow 7 AM": the next 07:00 after [now].
  static DateTime nextMorning(DateTime now, {int hour = 7}) {
    final today = DateTime(now.year, now.month, now.day, hour);
    return now.isBefore(today) ? today : DateTime(now.year, now.month, now.day + 1, hour);
  }

  /// "7:00 AM", "10:30 PM".
  static String clock(DateTime t) {
    final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
    return '$h:${t.minute.toString().padLeft(2, '0')} ${t.hour < 12 ? 'AM' : 'PM'}';
  }

  /// "22:00" → "10:00 PM" (falls back to the raw text).
  static String clockOf(String hhmm) {
    final m = parseMinutes(hhmm);
    if (m == null) return hhmm;
    return clock(DateTime(2000, 1, 1, m ~/ 60, m % 60));
  }
}

/// shared_preferences storage (readable from the background FCM isolate).
class AlarmQuietStore {
  AlarmQuietStore._();

  static const kShopEnabled = 'alarm_shop_quiet_enabled';
  static const kShopStart = 'alarm_shop_quiet_start';
  static const kShopEnd = 'alarm_shop_quiet_end';
  static const kShopAllowUrgent = 'alarm_shop_quiet_allow_urgent';
  static const kFollowShop = 'alarm_follow_shop';
  static const kOwnEnabled = 'alarm_own_quiet_enabled';
  static const kOwnStart = 'alarm_own_quiet_start';
  static const kOwnEnd = 'alarm_own_quiet_end';
  static const kSilencedUntil = 'alarm_silenced_until_ms';

  /// Save the shop's hours whenever /api/config loads.
  static Future<void> cacheShopConfig(Map<String, String> cfg) async {
    if (cfg.isEmpty) return; // offline / error: keep the last good copy
    try {
      final s = ShopQuietHours.fromConfig(cfg);
      final p = await SharedPreferences.getInstance();
      await p.setBool(kShopEnabled, s.enabled);
      await p.setString(kShopStart, s.start);
      await p.setString(kShopEnd, s.end);
      await p.setBool(kShopAllowUrgent, s.allowUrgent);
      // How test orders ring (silent | off | ring), for the local reminders.
      await p.setString(kTestOrderMode, (cfg['test_order_alarm_mode'] ?? 'silent').trim().toLowerCase());
    } catch (_) {}
  }

  static const kTestOrderMode = 'alarm_test_order_mode';

  /// The shop's test_order_alarm_mode (cached; default silent).
  static Future<String> testOrderMode() async {
    try {
      return (await SharedPreferences.getInstance()).getString(kTestOrderMode) ?? 'silent';
    } catch (_) {
      return 'silent';
    }
  }

  static ShopQuietHours readShop(SharedPreferences p) => ShopQuietHours(
        enabled: p.getBool(kShopEnabled) ?? false,
        start: p.getString(kShopStart) ?? '22:00',
        end: p.getString(kShopEnd) ?? '07:00',
        allowUrgent: p.getBool(kShopAllowUrgent) ?? true,
      );

  static DeviceQuietPrefs readDevice(SharedPreferences p) {
    final ms = p.getInt(kSilencedUntil);
    return DeviceQuietPrefs(
      followShop: p.getBool(kFollowShop) ?? true,
      ownEnabled: p.getBool(kOwnEnabled) ?? false,
      ownStart: p.getString(kOwnStart) ?? '22:00',
      ownEnd: p.getString(kOwnEnd) ?? '07:00',
      silencedUntil: ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms),
    );
  }

  static Future<void> writeDevice(DeviceQuietPrefs d) async {
    final p = await SharedPreferences.getInstance();
    await p.setBool(kFollowShop, d.followShop);
    await p.setBool(kOwnEnabled, d.ownEnabled);
    await p.setString(kOwnStart, d.ownStart);
    await p.setString(kOwnEnd, d.ownEnd);
    final until = d.silencedUntil;
    if (until == null) {
      await p.remove(kSilencedUntil);
    } else {
      await p.setInt(kSilencedUntil, until.millisecondsSinceEpoch);
    }
  }

  /// Should an alert ring right now on this device? Any storage trouble →
  /// ring (never lose an alarm because of a settings glitch).
  static Future<QuietDecision> decideNow({required bool urgent, bool isTest = false}) async {
    if (isTest) return const QuietDecision(true, QuietReason.test);
    try {
      final p = await SharedPreferences.getInstance();
      // The background isolate keeps its own cache; pick up changes made in
      // the app since it started.
      await p.reload();
      return AlarmQuietHours.decide(
        now: DateTime.now(),
        shop: readShop(p),
        device: readDevice(p),
        urgent: urgent,
      );
    } catch (_) {
      return const QuietDecision(true, QuietReason.ring);
    }
  }
}

/// UI state for Account → Alarm sound and the home "silenced" banner.
class AlarmQuietState {
  final ShopQuietHours shop;
  final DeviceQuietPrefs device;
  const AlarmQuietState({this.shop = const ShopQuietHours(), this.device = const DeviceQuietPrefs()});

  /// When a manual silence is active, its end time; else null.
  DateTime? silencedUntil(DateTime now) {
    final u = device.silencedUntil;
    return u != null && now.isBefore(u) ? u : null;
  }
}

class AlarmQuietNotifier extends StateNotifier<AlarmQuietState> {
  AlarmQuietNotifier() : super(const AlarmQuietState()) {
    load();
  }

  Future<void> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.reload();
      if (!mounted) return;
      state = AlarmQuietState(shop: AlarmQuietStore.readShop(p), device: AlarmQuietStore.readDevice(p));
    } catch (_) {}
  }

  /// Fresh shop hours from /api/config (also cached for the background isolate).
  Future<void> setShopConfig(Map<String, String> cfg) async {
    if (cfg.isEmpty) return;
    if (mounted) state = AlarmQuietState(shop: ShopQuietHours.fromConfig(cfg), device: state.device);
    await AlarmQuietStore.cacheShopConfig(cfg);
  }

  Future<void> _save(DeviceQuietPrefs d) async {
    if (mounted) state = AlarmQuietState(shop: state.shop, device: d);
    try {
      await AlarmQuietStore.writeDevice(d);
    } catch (_) {}
  }

  Future<void> setFollowShop(bool v) => _save(state.device.copyWith(followShop: v));
  Future<void> setOwnEnabled(bool v) => _save(state.device.copyWith(ownEnabled: v));
  Future<void> setOwnStart(String v) => _save(state.device.copyWith(ownStart: v));
  Future<void> setOwnEnd(String v) => _save(state.device.copyWith(ownEnd: v));
  Future<void> silenceFor(Duration d) =>
      _save(state.device.copyWith(silencedUntil: DateTime.now().add(d)));
  Future<void> silenceUntilMorning() =>
      _save(state.device.copyWith(silencedUntil: AlarmQuietHours.nextMorning(DateTime.now())));
  Future<void> turnAlarmBackOn() => _save(state.device.copyWith(clearSilence: true));
}

final alarmQuietProvider = StateNotifierProvider<AlarmQuietNotifier, AlarmQuietState>((ref) {
  final n = AlarmQuietNotifier();
  // Shop hours follow /api/config (re-read on every resume).
  ref.listen<AsyncValue<Map<String, String>>>(opsConfigProvider, (_, next) {
    final cfg = next.valueOrNull;
    if (cfg != null) n.setShopConfig(cfg);
  }, fireImmediately: true);
  return n;
});
