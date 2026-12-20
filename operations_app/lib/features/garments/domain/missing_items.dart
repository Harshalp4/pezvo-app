// Missing / found / return-to-customer: the "staff are never stuck" path
// for a garment that can't be found or can't be scanned. Pure Dart (no
// Flutter imports) so it is unit-tested directly.

import 'package:pezvo_operations/features/garments/domain/garment_models.dart';

/// Why a garment is reported missing. Codes are what the server stores.
class MissingReason {
  final String code;
  final String label;
  const MissingReason(this.code, this.label);
}

const missingReasons = [
  MissingReason('cant_find', "Can't find"),
  MissingReason('damaged', 'Damaged in process'),
  MissingReason('customer_took', 'Customer took it back'),
  MissingReason('other', 'Other'),
];

/// Label for a reason code; the code itself for an unknown one.
String missingReasonLabel(String? code) {
  for (final r in missingReasons) {
    if (r.code == code) return r.label;
  }
  return code == null || code.trim().isEmpty ? 'Missing' : code;
}

/// Quick reasons for "Confirm by hand" (checked without a scan).
const manualCheckReasons = [
  'Tag unreadable',
  'Scanner not working',
  'Tag fell off',
  'Tag damaged',
];

/// Reason recorded with a pack-check reprint of a damaged tag.
const tagDamagedReason = 'Tag damaged';

String _items(int n) => n == 1 ? '1 item' : '$n items';

/// "1 item missing" / "3 items missing"; null for 0.
String? itemsMissingText(int n) => n > 0 ? '${_items(n)} missing' : null;

/// "1 item to return" / "2 items to return"; null for 0.
String? itemsToReturnText(int n) => n > 0 ? '${_items(n)} to return' : null;

/// "1 item lost"; null for 0.
String? itemsLostText(int n) => n > 0 ? '${_items(n)} lost' : null;

/// Flag for one garment, most important first, or null when nothing is off.
/// [handedOverManually] / [packedManually] only show when nothing worse.
String? pieceFlagText({
  bool isMissing = false,
  bool isLost = false,
  bool returnPending = false,
  bool foundAfterMissing = false,
  bool packedManually = false,
  bool handedOverManually = false,
}) {
  if (isLost) return 'Lost';
  if (isMissing) return 'Missing';
  if (returnPending) return 'Found · return to customer';
  if (foundAfterMissing) return 'Found';
  if (handedOverManually) return 'Handed over by hand';
  if (packedManually) return 'Packed by hand';
  return null;
}

String? pieceModelFlag(PieceModel p) => pieceFlagText(
  isMissing: p.isMissing,
  isLost: p.isLost,
  returnPending: p.returnPending,
  foundAfterMissing: p.foundAt != null,
  packedManually: p.packedManually,
  handedOverManually: p.handedOverManually,
);

/// What staff filled in on the "Item missing" sheet.
class MissingReport {
  final String reasonCode;
  final String? note;

  /// Local file path of an optional photo (shop only).
  final String? photoPath;
  const MissingReport({required this.reasonCode, this.note, this.photoPath});
}

/// Reply of POST /garments/{id}/found.
class FoundResult {
  final PieceModel? piece;
  final String orderId;
  final String orderNumber;
  final String orderStatus;
  final bool delivered;
  final String message;

  const FoundResult({
    this.piece,
    this.orderId = '',
    this.orderNumber = '',
    this.orderStatus = '',
    this.delivered = false,
    required this.message,
  });

  factory FoundResult.fromJson(Map<String, dynamic> j) {
    final p = j['piece'];
    PieceModel? piece;
    if (p is Map) {
      try {
        piece = PieceModel.fromJson(Map<String, dynamic>.from(p));
      } catch (_) {}
    }
    final number = j['orderNumber'] is String ? j['orderNumber'] as String : '';
    final msg = j['message'] is String ? (j['message'] as String).trim() : '';
    final delivered = j['delivered'] == true;
    return FoundResult(
      piece: piece,
      orderId: j['orderId'] is String ? j['orderId'] as String : '',
      orderNumber: number,
      orderStatus: j['orderStatus'] is String ? j['orderStatus'] as String : '',
      delivered: delivered,
      message: msg.isNotEmpty
          ? msg
          : delivered
          ? 'Found — the order was already delivered. Keep it aside for a return trip.'
          : 'Found${number.isEmpty ? '' : ' — this belongs to $number'}.',
    );
  }
}
