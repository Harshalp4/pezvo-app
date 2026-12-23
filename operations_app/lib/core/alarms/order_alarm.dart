/// Per-order alarm (set by the shop for test orders or on purpose).
///
/// The server sends `alarmMode` (ring | silent | off, already the EFFECTIVE
/// value: the order's own mode, or the shop's test-order mode) and `isTest`
/// on every job push and in job lists.
enum OrderAlarm { ring, silent, off }

/// What a job push / list row says about the order's alarm. Missing or
/// unknown values (older servers) = ring, so nothing changes for them.
OrderAlarm orderAlarmFrom(Object? value) {
  switch (value?.toString().trim().toLowerCase()) {
    case 'off':
      return OrderAlarm.off;
    case 'silent':
      return OrderAlarm.silent;
    default:
      return OrderAlarm.ring;
  }
}

/// True for a test order (push `isTest`, list `isTest`).
bool isTestOrderFlag(Object? value) => value == true || value?.toString().toLowerCase() == 'true';

/// How the phone shows a job alert for an order.
enum AlarmPresentation {
  /// Usual rules (quiet hours may still silence it).
  normal,

  /// Show it in the list / shade, never ring, never take over the screen.
  quiet,

  /// Show nothing at all.
  none,
}

/// Decision for one alert. The alarm self-test always rings normally.
AlarmPresentation alarmPresentation({required OrderAlarm alarm, bool selfTest = false}) {
  if (selfTest) return AlarmPresentation.normal;
  switch (alarm) {
    case OrderAlarm.off:
      return AlarmPresentation.none;
    case OrderAlarm.silent:
      return AlarmPresentation.quiet;
    case OrderAlarm.ring:
      return AlarmPresentation.normal;
  }
}

/// Decision straight from a push / SignalR data map.
AlarmPresentation alarmPresentationFromData(Map<dynamic, dynamic> data, {bool selfTest = false}) =>
    alarmPresentation(alarm: orderAlarmFrom(data['alarmMode']), selfTest: selfTest);

/// "Alarm off · by Ravi · testing app" / "Silent · by Ravi". Null when the
/// order's alarm is Normal (nothing to say).
String? orderAlarmNote({String? mode, String? by, String? reason}) {
  final m = (mode ?? '').toLowerCase();
  final label = m == 'off'
      ? 'Alarm off'
      : m == 'silent'
          ? 'Silent'
          : null;
  if (label == null) return null;
  return [
    label,
    if (by != null && by.trim().isNotEmpty) 'by ${by.trim()}',
    if (reason != null && reason.trim().isNotEmpty) reason.trim(),
  ].join(' · ');
}

/// Test flag + the order's own alarm, as job lists / details send them
/// (`isTest`, `alarmMode` = Normal | Silent | Off, `alarmChangedBy`,
/// `alarmReason`). Older servers send none of it: a plain order.
class OrderAlarmTags {
  final bool isTest;

  /// The order's own mode: 'Normal' | 'Silent' | 'Off'.
  final String alarmMode;
  final String? changedBy;
  final String? reason;

  const OrderAlarmTags({this.isTest = false, this.alarmMode = 'Normal', this.changedBy, this.reason});

  static const none = OrderAlarmTags();

  factory OrderAlarmTags.fromJson(Map<dynamic, dynamic>? json) {
    if (json == null) return none;
    String? s(String k) {
      final v = json[k]?.toString().trim();
      return v == null || v.isEmpty ? null : v;
    }

    final mode = (s('alarmMode') ?? 'Normal').toLowerCase();
    return OrderAlarmTags(
      isTest: isTestOrderFlag(json['isTest']),
      alarmMode: mode == 'off'
          ? 'Off'
          : mode == 'silent'
              ? 'Silent'
              : 'Normal',
      changedBy: s('alarmChangedBy'),
      reason: s('alarmReason'),
    );
  }

  bool get isOff => alarmMode == 'Off';
  bool get isSilent => alarmMode == 'Silent';

  /// "Alarm off · by Ravi · testing" (null when Normal).
  String? get note => orderAlarmNote(mode: alarmMode, by: changedBy, reason: reason);

  /// Effective alarm on this phone: the order's own mode, else a test order
  /// follows the shop's test_order_alarm_mode (default silent).
  OrderAlarm effective(String? testOrderAlarmMode) {
    if (isOff) return OrderAlarm.off;
    if (isSilent) return OrderAlarm.silent;
    if (!isTest) return OrderAlarm.ring;
    switch ((testOrderAlarmMode ?? '').trim().toLowerCase()) {
      case 'off':
        return OrderAlarm.off;
      case 'ring':
      case 'normal':
        return OrderAlarm.ring;
      default:
        return OrderAlarm.silent;
    }
  }

  OrderAlarmTags copyWith({String? alarmMode, String? changedBy, String? reason, bool? isTest}) => OrderAlarmTags(
        isTest: isTest ?? this.isTest,
        alarmMode: alarmMode ?? this.alarmMode,
        changedBy: changedBy ?? this.changedBy,
        reason: reason ?? this.reason,
      );
}

/// Pure: keep or drop test orders from a job list ("Hide test" chip).
List<T> withoutTestOrders<T>(List<T> items, OrderAlarmTags Function(T) tagsOf, {required bool hide}) =>
    hide ? items.where((e) => !tagsOf(e).isTest).toList() : items;
