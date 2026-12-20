/// Delivery time choices: what GET /api/slots/delivery (booking) and
/// GET /api/orders/{id}/delivery-slots (after booking) return, plus the pure
/// rules for which slots a customer may pick and which one is pre-selected.
///
/// Everything parses tolerantly: older servers send none of this, and a
/// malformed entry is skipped instead of failing the whole list.
library;

import 'package:pezvo_app/core/utils/slot_format.dart';

String? _str(Object? v) {
  if (v == null) return null;
  final s = v.toString().trim();
  return s.isEmpty ? null : s;
}

bool _bool(Object? v, {bool fallback = false}) {
  if (v is bool) return v;
  if (v is num) return v != 0;
  if (v is String) {
    final s = v.trim().toLowerCase();
    if (s == 'true') return true;
    if (s == 'false') return false;
  }
  return fallback;
}

int _int(Object? v) {
  if (v is num) return v.toInt();
  if (v is String) return int.tryParse(v.trim()) ?? 0;
  return 0;
}

/// "2026-12-22" (also accepts "2026-12-22T00:00:00") → "2026-12-22".
String? _dateOnly(Object? v) {
  final s = _str(v);
  if (s == null) return null;
  final d = DateTime.tryParse(s);
  if (d == null) return null;
  return '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';
}

/// One delivery window on one day.
class DeliverySlotOption {
  final String id;
  final String startTime;
  final String endTime;

  /// Places left (informational).
  final int available;
  final bool isFull;

  /// Before the clothes can be ready (turnaround not met yet).
  final bool isTooEarly;

  /// The earliest window the clothes can be delivered in.
  final bool isEarliest;

  const DeliverySlotOption({
    required this.id,
    required this.startTime,
    required this.endTime,
    this.available = 0,
    this.isFull = false,
    this.isTooEarly = false,
    this.isEarliest = false,
  });

  /// null when the entry has no id (can't be booked).
  static DeliverySlotOption? tryParse(Object? json) {
    if (json is! Map) return null;
    final id = _str(json['id']);
    if (id == null) return null;
    return DeliverySlotOption(
      id: id,
      startTime: _str(json['startTime']) ?? '',
      endTime: _str(json['endTime']) ?? '',
      available: _int(json['available']),
      isFull: _bool(json['isFull']),
      isTooEarly: _bool(json['isTooEarly']),
      isEarliest: _bool(json['isEarliest']),
    );
  }

  /// Customers are only offered windows that aren't full or too early.
  bool get isSelectable => !isFull && !isTooEarly;

  /// "10 AM–12 PM".
  String get label =>
      friendlyTimeRange(startTime, endTime) ??
      [startTime, endTime].where((s) => s.isNotEmpty).join(' – ');
}

/// One day of delivery windows.
class DeliveryDayOption {
  final String date; // YYYY-MM-DD
  final String label; // "Tomorrow" (from the server; friendly fallback)
  final List<DeliverySlotOption> slots;

  const DeliveryDayOption({
    required this.date,
    required this.label,
    required this.slots,
  });

  static DeliveryDayOption? tryParse(Object? json) {
    if (json is! Map) return null;
    final date = _dateOnly(json['date']);
    if (date == null) return null;
    final raw = json['slots'];
    final slots = <DeliverySlotOption>[
      if (raw is List)
        for (final s in raw)
          if (DeliverySlotOption.tryParse(s) case final slot?) slot,
    ];
    return DeliveryDayOption(
      date: date,
      label: _str(json['label']) ?? friendlyDay(DateTime.parse(date)),
      slots: slots,
    );
  }

  List<DeliverySlotOption> get selectableSlots => [
    for (final s in slots)
      if (s.isSelectable) s,
  ];
}

/// The chosen delivery day + window.
class DeliveryChoice {
  final String date; // YYYY-MM-DD
  final String slotId;
  final String startTime;
  final String endTime;

  /// The server's "Earliest available" suggestion.
  final bool isEarliest;

  const DeliveryChoice({
    required this.date,
    required this.slotId,
    this.startTime = '',
    this.endTime = '',
    this.isEarliest = false,
  });

  /// "Mon 22 Dec · 10 AM–12 PM" (or "Tomorrow · …").
  String displayLabel({DateTime? now}) =>
      friendlySlot(date, startTime, endTime, now: now);

  @override
  bool operator ==(Object other) =>
      other is DeliveryChoice && other.date == date && other.slotId == slotId;

  @override
  int get hashCode => Object.hash(date, slotId);

  @override
  String toString() => 'DeliveryChoice($date, $slotId)';
}

/// The whole delivery-slot answer.
class DeliveryOptions {
  final String? earliestDate;
  final DateTime? earliestAt;

  /// false once the order is out for delivery / delivered / cancelled.
  final bool canChange;

  /// Why it can't be changed (shown as is).
  final String? reason;
  final String? selectedDate;
  final String? selectedSlotId;
  final String? suggestedDate;
  final String? suggestedSlotId;
  final List<DeliveryDayOption> days;

  const DeliveryOptions({
    this.earliestDate,
    this.earliestAt,
    this.canChange = true,
    this.reason,
    this.selectedDate,
    this.selectedSlotId,
    this.suggestedDate,
    this.suggestedSlotId,
    this.days = const [],
  });

  factory DeliveryOptions.fromJson(Map<String, dynamic> json) {
    final suggested = json['suggested'];
    final rawDays = json['days'];
    return DeliveryOptions(
      earliestDate: _dateOnly(json['earliestDate']),
      earliestAt: DateTime.tryParse(_str(json['earliestAt']) ?? ''),
      canChange: _bool(json['canChange'], fallback: true),
      reason: _str(json['reason']),
      selectedDate: _dateOnly(json['selectedDate']),
      selectedSlotId: _str(json['selectedSlotId']),
      suggestedDate: suggested is Map ? _dateOnly(suggested['date']) : null,
      suggestedSlotId: suggested is Map ? _str(suggested['slotId']) : null,
      days: [
        if (rawDays is List)
          for (final d in rawDays)
            if (DeliveryDayOption.tryParse(d) case final day?) day,
      ],
    );
  }

  /// Days the customer can pick from: only selectable windows, and only
  /// days with at least one of them.
  List<DeliveryDayOption> get offerableDays => [
    for (final d in days)
      if (d.selectableSlots.isNotEmpty)
        DeliveryDayOption(
          date: d.date,
          label: d.label,
          slots: d.selectableSlots,
        ),
  ];

  bool get hasChoices => offerableDays.isNotEmpty;

  /// The offerable window [slotId] on [date], or null.
  DeliveryChoice? choiceFor(String? date, String? slotId) {
    if (date == null || slotId == null) return null;
    for (final d in offerableDays) {
      if (d.date != date) continue;
      for (final s in d.slots) {
        if (s.id == slotId) {
          return DeliveryChoice(
            date: d.date,
            slotId: s.id,
            startTime: s.startTime,
            endTime: s.endTime,
            isEarliest: date == suggestedDate && slotId == suggestedSlotId,
          );
        }
      }
    }
    return null;
  }

  /// The server's suggestion when it can still be picked, else the first
  /// window marked earliest, else the first offerable window.
  DeliveryChoice? get suggestedChoice {
    final s = choiceFor(suggestedDate, suggestedSlotId);
    if (s != null) return s;
    final days = offerableDays;
    for (final d in days) {
      for (final slot in d.slots) {
        if (slot.isEarliest) {
          return DeliveryChoice(
            date: d.date,
            slotId: slot.id,
            startTime: slot.startTime,
            endTime: slot.endTime,
            isEarliest: true,
          );
        }
      }
    }
    if (days.isEmpty) return null;
    final first = days.first.slots.first;
    return DeliveryChoice(
      date: days.first.date,
      slotId: first.id,
      startTime: first.startTime,
      endTime: first.endTime,
      isEarliest: true,
    );
  }

  /// What the picker starts on: the order's current window if it's still
  /// offerable, else the suggestion.
  DeliveryChoice? get initialChoice =>
      choiceFor(selectedDate, selectedSlotId) ?? suggestedChoice;
}

/// Booking: which delivery window to send with the order, given fresh
/// [options]. A window the customer picked themselves ([userPicked]) is kept
/// while it's still offerable; otherwise (untouched, or no longer offered
/// after the pickup time or care level changed) the suggestion is used.
/// null → book without a delivery window.
DeliveryChoice? resolveDeliveryChoice(
  DeliveryOptions? options, {
  DeliveryChoice? current,
  bool userPicked = false,
}) {
  if (options == null || !options.hasChoices) return null;
  if (userPicked && current != null) {
    final still = options.choiceFor(current.date, current.slotId);
    if (still != null) return still;
  }
  return options.suggestedChoice;
}

/// Inputs of GET /api/slots/delivery. Value-equal, so it can key a provider.
class DeliveryOptionsQuery {
  final String pickupDate; // YYYY-MM-DD
  final String? pickupSlotId;
  final String? careLevel;
  final bool express;
  final bool urgent;

  const DeliveryOptionsQuery({
    required this.pickupDate,
    this.pickupSlotId,
    this.careLevel,
    this.express = false,
    this.urgent = false,
  });

  Map<String, dynamic> toQueryParameters() => {
    'pickupDate': pickupDate,
    if (pickupSlotId != null && pickupSlotId!.isNotEmpty)
      'pickupSlotId': pickupSlotId,
    if (careLevel != null && careLevel!.isNotEmpty) 'careLevel': careLevel,
    'express': express,
    'urgent': urgent,
  };

  @override
  bool operator ==(Object other) =>
      other is DeliveryOptionsQuery &&
      other.pickupDate == pickupDate &&
      other.pickupSlotId == pickupSlotId &&
      other.careLevel == careLevel &&
      other.express == express &&
      other.urgent == urgent;

  @override
  int get hashCode =>
      Object.hash(pickupDate, pickupSlotId, careLevel, express, urgent);
}

/// The care level to send with a delivery query when the basket mixes
/// levels: the one that takes longest (its turnaround hours, or
/// [standardHours] when it has none), since the clothes come back together.
/// Ties go to the more careful level (express > premium > regular).
/// null when there are no levels.
String? deliveryCareLevelOf(
  Iterable<({String code, int? hours})> levels, {
  int standardHours = 48,
}) {
  const rank = {'regular': 1, 'premium': 2, 'express': 3};
  String? best;
  var bestHours = -1;
  for (final l in levels) {
    final c = l.code.trim().toLowerCase();
    if (c.isEmpty) continue;
    final h = l.hours ?? standardHours;
    if (best == null ||
        h > bestHours ||
        (h == bestHours && (rank[c] ?? 0) > (rank[best] ?? 0))) {
      best = c;
      bestHours = h;
    }
  }
  return best;
}
