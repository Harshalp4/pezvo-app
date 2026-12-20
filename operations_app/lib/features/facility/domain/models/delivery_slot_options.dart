// Delivery time choices for one order, from
// GET /api/facility/orders/{id}/delivery-slots. Pure Dart (no Flutter) so the
// sheet's selection rules can be unit tested.

import 'package:pezvo_operations/core/care/ops_list_filter.dart';

class DeliverySlotChoice {
  final String id;
  final String startTime; // "10:00"
  final String endTime; // "12:00"
  final bool available;
  final bool isFull;
  final bool isTooEarly;
  final bool isEarliest;

  const DeliverySlotChoice({
    required this.id,
    required this.startTime,
    required this.endTime,
    this.available = true,
    this.isFull = false,
    this.isTooEarly = false,
    this.isEarliest = false,
  });

  factory DeliverySlotChoice.fromJson(Map<String, dynamic> json) {
    final full = json['isFull'] == true;
    final early = json['isTooEarly'] == true;
    return DeliverySlotChoice(
      id: json['id']?.toString() ?? '',
      startTime: json['startTime']?.toString() ?? '',
      endTime: json['endTime']?.toString() ?? '',
      available: json['available'] is bool
          ? json['available'] as bool
          : !(full || early),
      isFull: full,
      isTooEarly: early,
      isEarliest: json['isEarliest'] == true,
    );
  }

  /// "10 AM–12 PM" (raw times when unparseable).
  String get label {
    final s = OpsSlot.parse(start: startTime, end: endTime);
    return s?.timeLabel ?? '$startTime–$endTime';
  }

  /// Small note under the chip. Staff may still pick these slots.
  String? get note {
    if (isTooEarly) return 'Before ready time';
    if (isFull) return 'Full';
    return null;
  }
}

class DeliverySlotDay {
  final String date; // "2026-12-22"
  final String label; // "Tomorrow"
  final List<DeliverySlotChoice> slots;

  const DeliverySlotDay({
    required this.date,
    required this.label,
    required this.slots,
  });

  factory DeliverySlotDay.fromJson(Map<String, dynamic> json) {
    final date = json['date']?.toString() ?? '';
    final d = date.length >= 10 ? date.substring(0, 10) : date;
    return DeliverySlotDay(
      date: d,
      label: (json['label']?.toString().trim().isNotEmpty ?? false)
          ? json['label'].toString()
          : d,
      slots: [
        for (final e in (json['slots'] as List<dynamic>? ?? const []))
          if (e is Map<String, dynamic>) DeliverySlotChoice.fromJson(e),
      ],
    );
  }
}

class DeliverySlotOptions {
  final DateTime? earliestAt;
  final bool canChange;
  final String? reason;
  final String? selectedDate;
  final String? selectedSlotId;
  final String? suggestedDate;
  final String? suggestedSlotId;
  final List<DeliverySlotDay> days;

  const DeliverySlotOptions({
    this.earliestAt,
    this.canChange = true,
    this.reason,
    this.selectedDate,
    this.selectedSlotId,
    this.suggestedDate,
    this.suggestedSlotId,
    this.days = const [],
  });

  factory DeliverySlotOptions.fromJson(Map<String, dynamic> json) {
    String? str(dynamic v) {
      if (v == null) return null;
      final s = v.toString().trim();
      return s.isEmpty ? null : s;
    }

    String? day(dynamic v) {
      final s = str(v);
      return s == null ? null : (s.length >= 10 ? s.substring(0, 10) : s);
    }

    final suggested = json['suggested'];
    return DeliverySlotOptions(
      earliestAt: json['earliestAt'] is String
          ? DateTime.tryParse(json['earliestAt'] as String)?.toLocal()
          : null,
      canChange: json['canChange'] as bool? ?? true,
      reason: str(json['reason']),
      selectedDate: day(json['selectedDate']),
      selectedSlotId: str(json['selectedSlotId']),
      suggestedDate: suggested is Map ? day(suggested['date']) : null,
      suggestedSlotId: suggested is Map ? str(suggested['slotId']) : null,
      days: [
        for (final e in (json['days'] as List<dynamic>? ?? const []))
          if (e is Map<String, dynamic>) DeliverySlotDay.fromJson(e),
      ],
    );
  }

  bool get hasCurrent => selectedDate != null && selectedSlotId != null;

  DeliverySlotDay? dayFor(String? date) {
    for (final d in days) {
      if (d.date == date) return d;
    }
    return null;
  }

  bool _has(String? date, String? slotId) =>
      dayFor(date)?.slots.any((s) => s.id == slotId) ?? false;

  /// What the sheet opens on: the current time, else the suggested one, else
  /// the first open slot, else the first day with no slot picked.
  ({String? date, String? slotId}) initialSelection() {
    if (_has(selectedDate, selectedSlotId)) {
      return (date: selectedDate, slotId: selectedSlotId);
    }
    if (_has(suggestedDate, suggestedSlotId)) {
      return (date: suggestedDate, slotId: suggestedSlotId);
    }
    for (final d in days) {
      for (final s in d.slots) {
        if (s.available) return (date: d.date, slotId: s.id);
      }
    }
    if (selectedDate != null && dayFor(selectedDate) != null) {
      return (date: selectedDate, slotId: null);
    }
    return (date: days.isEmpty ? null : days.first.date, slotId: null);
  }

  /// Save is enabled once a slot is picked and it differs from the current.
  bool canSave(String? date, String? slotId) =>
      canChange &&
      _has(date, slotId) &&
      !(date == selectedDate && slotId == selectedSlotId);
}
