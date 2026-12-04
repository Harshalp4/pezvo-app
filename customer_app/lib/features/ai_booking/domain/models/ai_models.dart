// Models for the AI assistant (Book with AI + vision). Mirrors the API DTOs in
// Pezvo.API/Application/DTOs/Ai/AiDtos.cs.

/// A booking the AI resolved to real service/slot IDs, ready to confirm.
class ResolvedBooking {
  final String? serviceId;
  final String? serviceName;
  final String? serviceEmoji;
  final String? slotId;
  final String? date; // ISO yyyy-MM-dd
  final String? slotLabel;
  final String? addressLabel;
  final String urgency; // "normal" | "express"
  final double confidence;
  final List<AiGarment> items; // {name,count} the AI extracted (may be empty)

  const ResolvedBooking({
    this.serviceId,
    this.serviceName,
    this.serviceEmoji,
    this.slotId,
    this.date,
    this.slotLabel,
    this.addressLabel,
    this.urgency = 'normal',
    this.confidence = 0,
    this.items = const [],
  });

  factory ResolvedBooking.fromJson(Map<String, dynamic> j) => ResolvedBooking(
    serviceId: j['serviceId'] as String?,
    serviceName: j['serviceName'] as String?,
    serviceEmoji: j['serviceEmoji'] as String?,
    slotId: j['slotId'] as String?,
    date: j['date'] as String?,
    slotLabel: j['slotLabel'] as String?,
    addressLabel: j['addressLabel'] as String?,
    urgency: (j['urgency'] as String?) ?? 'normal',
    confidence: (j['confidence'] as num?)?.toDouble() ?? 0,
    items:
        (j['items'] as List<dynamic>?)
            ?.whereType<Map<String, dynamic>>()
            .map(AiGarment.fromJson)
            .toList() ??
        const [],
  );

  bool get isExpress => urgency == 'express';
}

/// Result of parsing a booking sentence.
class ParseBookingResult {
  final bool understood;
  final String reply;
  final ResolvedBooking? booking;

  const ParseBookingResult({
    required this.understood,
    required this.reply,
    this.booking,
  });

  factory ParseBookingResult.fromJson(Map<String, dynamic> j) =>
      ParseBookingResult(
        understood: j['understood'] as bool? ?? false,
        reply: j['reply'] as String? ?? '',
        booking:
            j['booking'] is Map<String, dynamic>
                ? ResolvedBooking.fromJson(j['booking'] as Map<String, dynamic>)
                : null,
      );
}

/// A garment the vision model spotted in a photo.
class AiGarment {
  final String name;
  final int count;
  final String? service;

  const AiGarment({required this.name, required this.count, this.service});

  factory AiGarment.fromJson(Map<String, dynamic> j) => AiGarment(
    name: j['name'] as String? ?? 'Item',
    count: j['count'] as int? ?? 1,
    service: j['service'] as String?,
  );
}

/// Result of a vision request (mode "count" → items, mode "care" → advice).
class ParseImageResult {
  final String kind; // "count" | "care"
  final List<AiGarment> items;
  final String? advice;
  final String reply;

  const ParseImageResult({
    required this.kind,
    this.items = const [],
    this.advice,
    this.reply = '',
  });

  factory ParseImageResult.fromJson(Map<String, dynamic> j) => ParseImageResult(
    kind: j['kind'] as String? ?? 'count',
    items:
        (j['items'] as List<dynamic>? ?? [])
            .whereType<Map<String, dynamic>>()
            .map(AiGarment.fromJson)
            .toList(),
    advice: j['advice'] as String?,
    reply: j['reply'] as String? ?? '',
  );
}
