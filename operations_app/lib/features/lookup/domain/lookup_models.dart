/// Scan lookup: one scanned/typed code → the parent order and everything
/// linked to it. Parsing is tolerant: missing or wrongly typed fields fall
/// back to empty values so an older/newer server never crashes the screen.
library;

String _s(Object? v, [String fallback = '']) =>
    v == null ? fallback : (v is String ? v : v.toString());

String? _sn(Object? v) {
  if (v == null) return null;
  final s = v is String ? v : v.toString();
  return s.trim().isEmpty ? null : s;
}

bool _b(Object? v) => v == true || v == 'true';

int _i(Object? v) => v is num ? v.toInt() : int.tryParse(_s(v)) ?? 0;

double _d(Object? v) => v is num ? v.toDouble() : double.tryParse(_s(v)) ?? 0;

DateTime? _dt(Object? v) {
  final s = _sn(v);
  if (s == null) return null;
  return DateTime.tryParse(s)?.toLocal();
}

List<String> _strings(Object? v) => v is List
    ? v.whereType<Object>().map(_s).where((s) => s.isNotEmpty).toList()
    : const [];

List<T> _list<T>(Object? v, T Function(Map<String, dynamic>) f) => v is List
    ? v.whereType<Map>().map((m) => f(Map<String, dynamic>.from(m))).toList()
    : <T>[];

Map<String, dynamic>? _map(Object? v) =>
    v is Map ? Map<String, dynamic>.from(v) : null;

class LookupMatch {
  final String kind; // piece | order
  final String code;
  final String? pieceId;
  const LookupMatch({required this.kind, required this.code, this.pieceId});

  bool get isPiece => kind == 'piece';

  factory LookupMatch.fromJson(Map<String, dynamic> j) => LookupMatch(
    kind: _s(j['kind'], 'order'),
    code: _s(j['code']),
    pieceId: _sn(j['pieceId']),
  );
}

class LookupOrder {
  final String id;
  final String orderNumber;
  final String status;
  final String statusLabel;
  final String? facilityStage;
  final DateTime? createdAt;
  final DateTime? pickupDate;
  final String? slotStart;
  final String? slotEnd;
  final bool isUrgent;
  final DateTime? readyAt;
  final DateTime? deliveredAt;
  final String careKind; // regular | premium | express
  final String? careLevelName;
  final String? area;
  final bool isExpressDelivery;
  final double totalAmount;
  final String paymentStatus;
  final String? paymentMethod;
  final String? specialInstructions;
  final String? facilityNotes;
  final String customerName;
  final String? customerPhone;
  final String? address;
  final String? pickupRiderName;
  final String? deliveryRiderName;
  final String? storeName;
  final bool garmentTrackingEnabled;
  final int itemCount;

  const LookupOrder({
    required this.id,
    required this.orderNumber,
    this.status = '',
    this.statusLabel = '',
    this.facilityStage,
    this.createdAt,
    this.pickupDate,
    this.slotStart,
    this.slotEnd,
    this.isUrgent = false,
    this.readyAt,
    this.deliveredAt,
    this.careKind = 'regular',
    this.careLevelName,
    this.area,
    this.isExpressDelivery = false,
    this.totalAmount = 0,
    this.paymentStatus = '',
    this.paymentMethod,
    this.specialInstructions,
    this.facilityNotes,
    this.customerName = 'Customer',
    this.customerPhone,
    this.address,
    this.pickupRiderName,
    this.deliveryRiderName,
    this.storeName,
    this.garmentTrackingEnabled = false,
    this.itemCount = 0,
  });

  factory LookupOrder.fromJson(Map<String, dynamic> j) => LookupOrder(
    id: _s(j['id']),
    orderNumber: _s(j['orderNumber']),
    status: _s(j['status']),
    statusLabel: _s(j['statusLabel'], _s(j['status'])),
    facilityStage: _sn(j['facilityStage']),
    createdAt: _dt(j['createdAt']),
    pickupDate: DateTime.tryParse(_s(j['pickupDate'])),
    slotStart: _sn(j['slotStart']),
    slotEnd: _sn(j['slotEnd']),
    isUrgent: _b(j['isUrgent']),
    readyAt: _dt(j['readyAt']),
    deliveredAt: _dt(j['deliveredAt']),
    careKind: _s(j['careKind'], 'regular'),
    careLevelName: _sn(j['careLevelName']),
    area: _sn(j['area']),
    isExpressDelivery: _b(j['isExpressDelivery']),
    totalAmount: _d(j['totalAmount']),
    paymentStatus: _s(j['paymentStatus']),
    paymentMethod: _sn(j['paymentMethod']),
    specialInstructions: _sn(j['specialInstructions']),
    facilityNotes: _sn(j['facilityNotes']),
    customerName: _sn(j['customerName']) ?? 'Customer',
    customerPhone: _sn(j['customerPhone']),
    address: _sn(j['address']),
    pickupRiderName: _sn(j['pickupRiderName']),
    deliveryRiderName: _sn(j['deliveryRiderName']),
    storeName: _sn(j['storeName']),
    garmentTrackingEnabled: _b(j['garmentTrackingEnabled']),
    itemCount: _i(j['itemCount']),
  );

  /// "20 Dec, 09:00–11:00" (24h). Null when nothing is booked.
  String? get slotText {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final time = slotStart != null && slotEnd != null
        ? '$slotStart–$slotEnd'
        : null;
    final d = pickupDate;
    final day = d == null ? null : '${d.day} ${months[d.month - 1]}';
    if (day != null && time != null) return '$day, $time';
    return day ?? time ?? (isUrgent ? 'Pickup now (urgent)' : null);
  }

  String get paymentText {
    final paid = switch (paymentStatus) {
      'Captured' => 'Paid',
      'Pending' => 'Not paid yet',
      '' => '',
      _ => paymentStatus,
    };
    return paymentMethod == null ? paid : '$paid · $paymentMethod';
  }
}

class LookupLine {
  final String id;
  final String label;
  final String? careLevel;
  final String? treatmentName;
  final int quantity;
  final int taggedCount;
  final double pricePerPiece;
  final double subtotal;

  const LookupLine({
    required this.id,
    required this.label,
    this.careLevel,
    this.treatmentName,
    this.quantity = 0,
    this.taggedCount = 0,
    this.pricePerPiece = 0,
    this.subtotal = 0,
  });

  factory LookupLine.fromJson(Map<String, dynamic> j) => LookupLine(
    id: _s(j['id']),
    label: _sn(j['label']) ?? _s(j['serviceName'], 'Item'),
    careLevel: _sn(j['careLevel']),
    treatmentName: _sn(j['treatmentName']),
    quantity: _i(j['quantity']),
    taggedCount: _i(j['taggedCount']),
    pricePerPiece: _d(j['pricePerPiece']),
    subtotal: _d(j['subtotal']),
  );
}

class LookupPiece {
  final String id;
  final String pieceCode;
  final String label;
  final String? garmentTypeName;
  final String serviceName;
  final String? componentLabel;
  final String? colour;
  final String? careNotes;
  final String? conditionNotes;
  final String? careLevel;
  final String stage;
  final bool isVoided;
  final String? voidReason;
  final bool isOnHold;
  final String? holdReason;
  final String? lineLabel;
  final String? parentPieceCode;
  final List<String> photoUrls;
  final DateTime? scannedInAt;
  final String? scannedInByName;
  final DateTime? packedAt;
  final String? packedByName;
  final DateTime? handedOverAt;
  final String? handedOverByName;
  final bool isMatch;

  const LookupPiece({
    required this.id,
    required this.pieceCode,
    this.label = '',
    this.garmentTypeName,
    this.serviceName = '',
    this.componentLabel,
    this.colour,
    this.careNotes,
    this.conditionNotes,
    this.careLevel,
    this.stage = '',
    this.isVoided = false,
    this.voidReason,
    this.isOnHold = false,
    this.holdReason,
    this.lineLabel,
    this.parentPieceCode,
    this.photoUrls = const [],
    this.scannedInAt,
    this.scannedInByName,
    this.packedAt,
    this.packedByName,
    this.handedOverAt,
    this.handedOverByName,
    this.isMatch = false,
  });

  factory LookupPiece.fromJson(Map<String, dynamic> j) => LookupPiece(
    id: _s(j['id']),
    pieceCode: _s(j['pieceCode']),
    label:
        _sn(j['label']) ??
        _sn(j['garmentTypeName']) ??
        _s(j['serviceName'], 'Garment'),
    garmentTypeName: _sn(j['garmentTypeName']),
    serviceName: _s(j['serviceName']),
    componentLabel: _sn(j['componentLabel']),
    colour: _sn(j['colour']),
    careNotes: _sn(j['careNotes']),
    conditionNotes: _sn(j['conditionNotes']),
    careLevel: _sn(j['careLevel']),
    stage: _s(j['stage']),
    isVoided: _b(j['isVoided']),
    voidReason: _sn(j['voidReason']),
    isOnHold: _b(j['isOnHold']),
    holdReason: _sn(j['holdReason']),
    lineLabel: _sn(j['lineLabel']),
    parentPieceCode: _sn(j['parentPieceCode']),
    photoUrls: _strings(j['photoUrls']),
    scannedInAt: _dt(j['scannedInAt']),
    scannedInByName: _sn(j['scannedInByName']),
    packedAt: _dt(j['packedAt']),
    packedByName: _sn(j['packedByName']),
    handedOverAt: _dt(j['handedOverAt']),
    handedOverByName: _sn(j['handedOverByName']),
    isMatch: _b(j['isMatch']),
  );
}

class LookupShoeItem {
  final String key;
  final String label;
  final List<String> photoUrls;
  const LookupShoeItem({
    required this.key,
    required this.label,
    this.photoUrls = const [],
  });

  factory LookupShoeItem.fromJson(Map<String, dynamic> j) => LookupShoeItem(
    key: _s(j['key']),
    label: _sn(j['label']) ?? 'Shoes',
    photoUrls: _strings(j['photoUrls']),
  );
}

class LookupEvent {
  final DateTime? at;
  final String title;
  final String? detail;
  final String? actorName;
  final String? pieceCode;
  const LookupEvent({
    this.at,
    required this.title,
    this.detail,
    this.actorName,
    this.pieceCode,
  });

  factory LookupEvent.fromJson(Map<String, dynamic> j) => LookupEvent(
    at: _dt(j['at']),
    title: _s(j['title'], 'Update'),
    detail: _sn(j['detail']),
    actorName: _sn(j['actorName']),
    pieceCode: _sn(j['pieceCode']),
  );
}

class LookupResult {
  /// found | not_found | invalid | unsupported | not_yours
  final String outcome;
  final String message;
  final LookupMatch? matched;
  final LookupOrder? order;
  final List<LookupLine> lines;
  final List<LookupPiece> pieces;
  final List<LookupShoeItem> shoeItems;
  final List<String> pickupPhotoUrls;
  final List<LookupEvent> timeline;
  final String? riderAssignmentId;

  const LookupResult({
    required this.outcome,
    required this.message,
    this.matched,
    this.order,
    this.lines = const [],
    this.pieces = const [],
    this.shoeItems = const [],
    this.pickupPhotoUrls = const [],
    this.timeline = const [],
    this.riderAssignmentId,
  });

  factory LookupResult.fromJson(Map<String, dynamic> j) {
    final order = _map(j['order']);
    final matched = _map(j['matched']);
    final outcome = _s(j['outcome'], order != null ? 'found' : 'not_found');
    return LookupResult(
      outcome: outcome,
      message: _sn(j['message']) ?? 'No order or garment has this code.',
      matched: matched == null ? null : LookupMatch.fromJson(matched),
      order: order == null ? null : LookupOrder.fromJson(order),
      lines: _list(j['lines'], LookupLine.fromJson),
      pieces: _list(j['pieces'], LookupPiece.fromJson),
      shoeItems: _list(j['shoeItems'], LookupShoeItem.fromJson),
      pickupPhotoUrls: _strings(j['pickupPhotoUrls']),
      timeline: _list(j['timeline'], LookupEvent.fromJson),
      riderAssignmentId: _sn(j['riderAssignmentId']),
    );
  }

  bool get found => outcome == 'found' && order != null;

  /// The garment that was scanned (null when an order number was scanned).
  LookupPiece? get matchedPiece {
    for (final p in pieces) {
      if (p.isMatch) return p;
    }
    final id = matched?.pieceId;
    if (id == null) return null;
    for (final p in pieces) {
      if (p.id == id) return p;
    }
    return null;
  }

  /// Scanned garment first, then active ones, voided last (stable otherwise).
  List<LookupPiece> get sortedPieces {
    final match = matchedPiece;
    int rank(LookupPiece p) => identical(p, match) ? 0 : (p.isVoided ? 2 : 1);
    final indexed = pieces.asMap().entries.toList()
      ..sort((a, b) {
        final r = rank(a.value).compareTo(rank(b.value));
        return r != 0 ? r : a.key.compareTo(b.key);
      });
    return indexed.map((e) => e.value).toList();
  }

  List<LookupPiece> get activePieces =>
      pieces.where((p) => !p.isVoided).toList();

  /// "2 of 3 scanned in · 1 of 3 packed · 0 of 3 handed over", or null.
  String? get progressText {
    final a = activePieces;
    if (a.isEmpty) {
      return pieces.isEmpty ? null : 'Every tag on this order was voided.';
    }
    final n = a.length;
    final s = a.where((p) => p.scannedInAt != null).length;
    final pk = a.where((p) => p.packedAt != null).length;
    final h = a.where((p) => p.handedOverAt != null).length;
    return '$s of $n scanned in · $pk of $n packed · $h of $n handed over';
  }
}
