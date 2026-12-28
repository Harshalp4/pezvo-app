import 'package:pezvo_app/core/utils/slot_format.dart';

class SlotModel {
  final String id;
  final String date;
  final String startTime;
  final String endTime;
  final bool available;
  final int? remainingCount;

  /// True when the slot's start time has already passed (client-side flag).
  final bool isExpired;

  /// The day's "golden hour" slot (decided by the API): booking it earns
  /// [goldenHourRupees] bonus Pezvo Cash on delivery (0 = no bonus).
  final bool isGoldenHour;
  final int goldenHourRupees;

  const SlotModel({
    required this.id,
    required this.date,
    required this.startTime,
    required this.endTime,
    required this.available,
    this.remainingCount,
    this.isExpired = false,
    this.isGoldenHour = false,
    this.goldenHourRupees = 0,
  });

  factory SlotModel.fromJson(Map<String, dynamic> json) {
    // The API sends `available` as the number of open places (e.g. 10), while
    // older payloads used a bool plus remainingCount/slotsLeft. Accept both.
    final rawAvailable = json['available'];
    final remaining =
        (json['remainingCount'] as num?)?.toInt() ??
        (json['slotsLeft'] as num?)?.toInt() ??
        (rawAvailable is num ? rawAvailable.toInt() : null);
    return SlotModel(
      id: json['id'] as String? ?? json['_id'] as String? ?? '',
      date: json['date'] as String? ?? '',
      startTime: json['startTime'] as String? ?? '',
      endTime: json['endTime'] as String? ?? '',
      available:
          rawAvailable is bool
              ? rawAvailable
              : (remaining != null && remaining > 0),
      remainingCount: remaining,
      isGoldenHour: json['isGoldenHour'] as bool? ?? false,
      goldenHourRupees: (json['goldenHourRupees'] as num?)?.floor() ?? 0,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'date': date,
      'startTime': startTime,
      'endTime': endTime,
      'available': available,
      if (remainingCount != null) 'remainingCount': remainingCount,
    };
  }

  String get displayTime => '${_hm(startTime)} – ${_hm(endTime)}';

  /// Compact label for chips, e.g. "6–8 PM" or "11 AM–1 PM".
  String get shortLabel => friendlyTimeRange(startTime, endTime) ?? displayTime;

  /// "08:00:00" -> "08:00"; leaves other formats untouched.
  static String _hm(String t) {
    if (t.contains(' ')) return t;
    final p = t.split(':');
    return p.length >= 2 ? '${p[0]}:${p[1]}' : t;
  }

  bool get isFull =>
      !available && (remainingCount == null || remainingCount == 0);

  bool get isLow =>
      available && !isExpired && remainingCount != null && remainingCount! <= 2;

  /// Whether this slot can be selected by the user right now.
  bool get isSelectable => available && !isExpired;

  SlotModel copyWith({
    String? id,
    String? date,
    String? startTime,
    String? endTime,
    bool? available,
    int? remainingCount,
    bool? isExpired,
  }) {
    return SlotModel(
      id: id ?? this.id,
      date: date ?? this.date,
      startTime: startTime ?? this.startTime,
      endTime: endTime ?? this.endTime,
      available: available ?? this.available,
      remainingCount: remainingCount ?? this.remainingCount,
      isExpired: isExpired ?? this.isExpired,
      isGoldenHour: isGoldenHour,
      goldenHourRupees: goldenHourRupees,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SlotModel && runtimeType == other.runtimeType && id == other.id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() =>
      'SlotModel(id: $id, date: $date, time: $startTime–$endTime, available: $available)';
}
