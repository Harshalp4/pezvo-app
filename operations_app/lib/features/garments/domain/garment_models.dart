// Garment-level tracking models. Mirrors api/Application/DTOs/Garments.

import 'package:pezvo_operations/core/care/care_levels.dart';

DateTime? _date(dynamic v) =>
    v is String ? DateTime.tryParse(v)?.toLocal() : null;
String? _s(dynamic v) => v is String && v.isNotEmpty ? v : null;
int _i(dynamic v) => (v as num?)?.toInt() ?? 0;
// Tolerant readers for fields an older server may not send.
bool _b(dynamic v) => v == true || v == 'true';
int _n(dynamic v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}') ?? 0;

class PieceModel {
  final String id;
  final String pieceCode;
  final String payload;
  final String orderId;
  final String orderNumber;
  final String? orderItemId;
  final String? parentPieceId;
  final int seq;
  final String serviceName;
  final String? garmentTypeName;
  final String route;
  final String routeLabel;
  final String routeAbbrev;
  final String? description;
  final String? componentLabel;
  final String? colour;
  final String? careNotes;
  final String? conditionNotes;
  final List<String> photoUrls;
  final String stage;
  final String? location;
  final bool isOnHold;
  final String? holdReason;
  final int reworkCount;
  final String tagStatus; // NotPrinted | Printed | Verified
  final int printCount;
  final DateTime? tagVerifiedAt;
  final DateTime? releasedAt;
  final bool isVoided;
  final String? voidReason;
  final DateTime? lastEventAt;
  final String? lastActorName;
  final List<String> nextSteps;

  /// Care level of the piece's line ("regular" | "premium" | "express");
  /// null for services without levels and older orders.
  final String? careLevel;

  // Missing / found / manual checks (absent on older servers).
  final bool isMissing;
  final DateTime? missingAt;
  final String? missingReason;
  final String? missingReasonLabel;
  final String? missingNote;
  final String? missingPhotoUrl;
  final String? missingByName;
  final DateTime? foundAt;
  final String? foundByName;
  final bool isLost;
  final DateTime? lostConfirmedAt;
  final String? lostResolution;
  final bool packedManually;
  final String? packedManualReason;
  final bool handedOverManually;
  final String? handedOverManualReason;

  /// Found after the order was delivered: take it back to the customer.
  final bool returnPending;

  const PieceModel({
    required this.id,
    required this.pieceCode,
    required this.payload,
    required this.orderId,
    required this.orderNumber,
    this.orderItemId,
    this.parentPieceId,
    required this.seq,
    required this.serviceName,
    this.garmentTypeName,
    required this.route,
    required this.routeLabel,
    required this.routeAbbrev,
    this.description,
    this.componentLabel,
    this.colour,
    this.careNotes,
    this.conditionNotes,
    this.photoUrls = const [],
    required this.stage,
    this.location,
    this.isOnHold = false,
    this.holdReason,
    this.reworkCount = 0,
    required this.tagStatus,
    this.printCount = 0,
    this.tagVerifiedAt,
    this.releasedAt,
    this.isVoided = false,
    this.voidReason,
    this.lastEventAt,
    this.lastActorName,
    this.nextSteps = const [],
    this.careLevel,
    this.isMissing = false,
    this.missingAt,
    this.missingReason,
    this.missingReasonLabel,
    this.missingNote,
    this.missingPhotoUrl,
    this.missingByName,
    this.foundAt,
    this.foundByName,
    this.isLost = false,
    this.lostConfirmedAt,
    this.lostResolution,
    this.packedManually = false,
    this.packedManualReason,
    this.handedOverManually = false,
    this.handedOverManualReason,
    this.returnPending = false,
  });

  bool get isVerified => tagStatus == 'Verified';
  bool get isPrinted => tagStatus != 'NotPrinted';
  bool get isComponent => parentPieceId != null;
  bool get isReleased => stage != 'Registered' && !isVoided;
  String get title => description ?? garmentTypeName ?? serviceName;

  factory PieceModel.fromJson(Map<String, dynamic> j) => PieceModel(
    id: j['id'] as String,
    pieceCode: j['pieceCode'] as String? ?? '',
    payload: j['payload'] as String? ?? '',
    orderId: j['orderId'] as String? ?? '',
    orderNumber: j['orderNumber'] as String? ?? '',
    orderItemId: _s(j['orderItemId']),
    parentPieceId: _s(j['parentPieceId']),
    seq: _i(j['seq']),
    serviceName: j['serviceName'] as String? ?? '',
    garmentTypeName: _s(j['garmentTypeName']),
    route: j['route'] as String? ?? '',
    routeLabel: j['routeLabel'] as String? ?? '',
    routeAbbrev: j['routeAbbrev'] as String? ?? '',
    description: _s(j['description']),
    componentLabel: _s(j['componentLabel']),
    colour: _s(j['colour']),
    careNotes: _s(j['careNotes']),
    conditionNotes: _s(j['conditionNotes']),
    photoUrls: (j['photoUrls'] as List<dynamic>? ?? const [])
        .whereType<String>()
        .toList(),
    stage: j['stage'] as String? ?? 'Registered',
    location: _s(j['location']),
    isOnHold: j['isOnHold'] as bool? ?? false,
    holdReason: _s(j['holdReason']),
    reworkCount: _i(j['reworkCount']),
    tagStatus: j['tagStatus'] as String? ?? 'NotPrinted',
    printCount: _i(j['printCount']),
    tagVerifiedAt: _date(j['tagVerifiedAt']),
    releasedAt: _date(j['releasedAt']),
    isVoided: j['isVoided'] as bool? ?? false,
    voidReason: _s(j['voidReason']),
    lastEventAt: _date(j['lastEventAt']),
    lastActorName: _s(j['lastActorName']),
    nextSteps: (j['nextSteps'] as List<dynamic>? ?? const [])
        .whereType<String>()
        .toList(),
    careLevel: normalizeCareLevelCode(j['careLevel']),
    isMissing: _b(j['isMissing']),
    missingAt: _date(j['missingAt']),
    missingReason: _s(j['missingReason']),
    missingReasonLabel: _s(j['missingReasonLabel']),
    missingNote: _s(j['missingNote']),
    missingPhotoUrl: _s(j['missingPhotoUrl']),
    missingByName: _s(j['missingByName']),
    foundAt: _date(j['foundAt']),
    foundByName: _s(j['foundByName']),
    isLost: _b(j['isLost']),
    lostConfirmedAt: _date(j['lostConfirmedAt']),
    lostResolution: _s(j['lostResolution']),
    packedManually: _b(j['packedManually']),
    packedManualReason: _s(j['packedManualReason']),
    handedOverManually: _b(j['handedOverManually']),
    handedOverManualReason: _s(j['handedOverManualReason']),
    returnPending: _b(j['returnPending']),
  );
}

class GarmentLine {
  final String orderItemId;
  final String label;
  final String serviceName;
  final String route;
  final int quantity;
  final int activePieces;
  final String? careLevelCode;
  const GarmentLine(
    this.orderItemId,
    this.label,
    this.serviceName,
    this.route,
    this.quantity,
    this.activePieces, {
    this.careLevelCode,
  });
  factory GarmentLine.fromJson(Map<String, dynamic> j) => GarmentLine(
    j['orderItemId'] as String,
    j['label'] as String? ?? '',
    j['serviceName'] as String? ?? '',
    j['route'] as String? ?? '',
    _i(j['quantity']),
    _i(j['activePieces']),
    careLevelCode: normalizeCareLevelCode(j['careLevelCode']),
  );
}

class Discrepancy {
  final String id;
  final String itemLabel;
  final int booked;
  final int received;
  final String? note;
  final bool isResolved;
  final String? resolution;
  final String? resolutionNote;
  const Discrepancy({
    required this.id,
    required this.itemLabel,
    required this.booked,
    required this.received,
    this.note,
    required this.isResolved,
    this.resolution,
    this.resolutionNote,
  });
  factory Discrepancy.fromJson(Map<String, dynamic> j) => Discrepancy(
    id: j['id'] as String,
    itemLabel: j['itemLabel'] as String? ?? '',
    booked: _i(j['booked']),
    received: _i(j['received']),
    note: _s(j['note']),
    isResolved: j['isResolved'] as bool? ?? false,
    resolution: _s(j['resolution']),
    resolutionNote: _s(j['resolutionNote']),
  );
}

class GarmentSummary {
  final int expected, active, printed, verified, released, onHold, voided;

  /// Open missing / closed as lost / found after delivery (to return) /
  /// packed without a scan. 0 on older servers.
  final int missing, lost, returnPending, packedManually;
  const GarmentSummary(
    this.expected,
    this.active,
    this.printed,
    this.verified,
    this.released,
    this.onHold,
    this.voided, {
    this.missing = 0,
    this.lost = 0,
    this.returnPending = 0,
    this.packedManually = 0,
  });
  factory GarmentSummary.fromJson(Map<String, dynamic> j) => GarmentSummary(
    _i(j['expected']),
    _i(j['active']),
    _i(j['printed']),
    _i(j['verified']),
    _i(j['released']),
    _i(j['onHold']),
    _i(j['voided']),
    missing: _n(j['missing']),
    lost: _n(j['lost']),
    returnPending: _n(j['returnPending']),
    packedManually: _n(j['packedManually']),
  );
}

class GarmentOrder {
  final String orderId;
  final String orderNumber;
  final String orderStatus;
  final String? facilityStage;
  final String mode; // off | optional | required
  final bool enrolled;
  final bool canEnrol;
  final String? cannotEnrolReason;
  final bool isAwaitingCount;
  final DateTime? countCheckedAt;
  final List<GarmentLine> lines;
  final List<Discrepancy> discrepancies;
  final List<PieceModel> pieces;
  final GarmentSummary summary;
  final List<String> releaseBlockers;
  final bool canRelease;

  const GarmentOrder({
    required this.orderId,
    required this.orderNumber,
    required this.orderStatus,
    this.facilityStage,
    required this.mode,
    required this.enrolled,
    required this.canEnrol,
    this.cannotEnrolReason,
    required this.isAwaitingCount,
    this.countCheckedAt,
    required this.lines,
    required this.discrepancies,
    required this.pieces,
    required this.summary,
    required this.releaseBlockers,
    required this.canRelease,
  });

  List<PieceModel> get activePieces =>
      pieces.where((p) => !p.isVoided).toList();
  List<Discrepancy> get openDiscrepancies =>
      discrepancies.where((d) => !d.isResolved).toList();
  bool get isReleased =>
      enrolled &&
      activePieces.isNotEmpty &&
      activePieces.every((p) => p.isReleased);
  bool get trackingAvailable => enrolled || (mode != 'off' && canEnrol);

  factory GarmentOrder.fromJson(Map<String, dynamic> j) => GarmentOrder(
    orderId: j['orderId'] as String,
    orderNumber: j['orderNumber'] as String? ?? '',
    orderStatus: j['orderStatus'] as String? ?? '',
    facilityStage: _s(j['facilityStage']),
    mode: j['mode'] as String? ?? 'off',
    enrolled: j['enrolled'] as bool? ?? false,
    canEnrol: j['canEnrol'] as bool? ?? false,
    cannotEnrolReason: _s(j['cannotEnrolReason']),
    isAwaitingCount: j['isAwaitingCount'] as bool? ?? false,
    countCheckedAt: _date(j['countCheckedAt']),
    lines: (j['lines'] as List<dynamic>? ?? const [])
        .map((e) => GarmentLine.fromJson(e as Map<String, dynamic>))
        .toList(),
    discrepancies: (j['discrepancies'] as List<dynamic>? ?? const [])
        .map((e) => Discrepancy.fromJson(e as Map<String, dynamic>))
        .toList(),
    pieces: (j['pieces'] as List<dynamic>? ?? const [])
        .map((e) => PieceModel.fromJson(e as Map<String, dynamic>))
        .toList(),
    summary: GarmentSummary.fromJson(
      j['summary'] as Map<String, dynamic>? ?? const {},
    ),
    releaseBlockers: (j['releaseBlockers'] as List<dynamic>? ?? const [])
        .whereType<String>()
        .toList(),
    canRelease: j['canRelease'] as bool? ?? false,
  );
}

class PieceEventModel {
  final String type;
  final String? fromStage;
  final String? toStage;
  final String? actorName;
  final String? location;
  final DateTime createdAt;
  final String? reason;
  final String? details;
  const PieceEventModel({
    required this.type,
    this.fromStage,
    this.toStage,
    this.actorName,
    this.location,
    required this.createdAt,
    this.reason,
    this.details,
  });
  factory PieceEventModel.fromJson(Map<String, dynamic> j) => PieceEventModel(
    type: j['type'] as String? ?? '',
    fromStage: _s(j['fromStage']),
    toStage: _s(j['toStage']),
    actorName: _s(j['actorName']),
    location: _s(j['location']),
    createdAt: _date(j['createdAt']) ?? DateTime.now(),
    reason: _s(j['reason']),
    details: _s(j['details']),
  );
}

class PieceDetail {
  final PieceModel piece;
  final List<PieceEventModel> events;
  final List<PieceModel> components;
  const PieceDetail(this.piece, this.events, this.components);
  factory PieceDetail.fromJson(Map<String, dynamic> j) => PieceDetail(
    PieceModel.fromJson(j['piece'] as Map<String, dynamic>),
    (j['events'] as List<dynamic>? ?? const [])
        .map((e) => PieceEventModel.fromJson(e as Map<String, dynamic>))
        .toList(),
    (j['components'] as List<dynamic>? ?? const [])
        .map((e) => PieceModel.fromJson(e as Map<String, dynamic>))
        .toList(),
  );
}

/// kind: piece | order | unsupported | invalid | not_found
class ScanResult {
  final String kind;
  final String message;
  final PieceModel? piece;
  final String? orderId;
  final String? orderNumber;
  const ScanResult(
    this.kind,
    this.message, {
    this.piece,
    this.orderId,
    this.orderNumber,
  });
  factory ScanResult.fromJson(Map<String, dynamic> j) => ScanResult(
    j['kind'] as String? ?? 'invalid',
    j['message'] as String? ?? '',
    piece: j['piece'] == null
        ? null
        : PieceModel.fromJson(j['piece'] as Map<String, dynamic>),
    orderId: _s(j['orderId']),
    orderNumber: _s(j['orderNumber']),
  );
}

/// outcome: verified | already | wrong_order | not_found | voided | invalid | not_a_tag
class VerifyResult {
  final String outcome;
  final String message;
  final PieceModel? piece;
  final GarmentOrder? order;
  const VerifyResult(this.outcome, this.message, this.piece, this.order);
  bool get ok => outcome == 'verified' || outcome == 'already';
  factory VerifyResult.fromJson(Map<String, dynamic> j) => VerifyResult(
    j['outcome'] as String? ?? 'invalid',
    j['message'] as String? ?? '',
    j['piece'] == null
        ? null
        : PieceModel.fromJson(j['piece'] as Map<String, dynamic>),
    j['order'] == null
        ? null
        : GarmentOrder.fromJson(j['order'] as Map<String, dynamic>),
  );
}
