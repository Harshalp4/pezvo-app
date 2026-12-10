import 'package:pezvo_operations/core/care/care_levels.dart';
import 'package:pezvo_operations/features/garments/domain/garment_models.dart';

/// Order-level details printed on every tag of an order. Both are optional:
/// a tag still prints (and scans) without them.
class TagLabelContext {
  final String? customerFirstName;
  final DateTime? dueAt;
  const TagLabelContext({this.customerFirstName, this.dueAt});

  static const empty = TagLabelContext();

  /// "Ravi Kumar" -> "Ravi". Empty / whitespace -> null.
  static String? firstName(String? fullName) {
    final parts = (fullName ?? '').trim().split(RegExp(r'\s+'));
    return parts.isEmpty || parts.first.isEmpty ? null : parts.first;
  }
}

/// Everything one physical tag shows. Printers (PDF or thermal) only see
/// this, never the API models.
class TagLabelData {
  /// Short code staff read and type, e.g. "G-7KQ2M". Also what the Code128
  /// barcode holds, so a 1D handheld scanner can read it.
  final String pieceCode;

  /// Full QR payload `pezvo:v1:piece:<id>` (used by the PDF QR).
  final String payload;
  final String orderNumber;

  /// "Shirt, Blue - W+I"
  final String itemName;
  final String? customerFirstName;
  final DateTime? dueAt;

  /// Care level code of the piece ("regular" | "premium" | "express");
  /// null prints no level (services without levels, older orders).
  final String? careLevelCode;

  const TagLabelData({
    required this.pieceCode,
    required this.payload,
    required this.orderNumber,
    required this.itemName,
    this.customerFirstName,
    this.dueAt,
    this.careLevelCode,
  });

  /// "REGULAR" / "PREMIUM" / "EXPRESS", or null when there's no level.
  String? get careLevelText => careLevelTagText(careLevelCode);

  /// Express pieces print the level inverted so they stand out on the rail.
  bool get isExpressCare => normalizeCareLevelCode(careLevelCode) == 'express';

  factory TagLabelData.fromPiece(
    PieceModel p, [
    TagLabelContext ctx = TagLabelContext.empty,
  ]) {
    final name = p.isComponent ? (p.componentLabel ?? p.title) : p.title;
    final desc = [name, if (p.colour != null) p.colour!].join(', ');
    return TagLabelData(
      pieceCode: p.pieceCode,
      payload: p.payload,
      orderNumber: p.orderNumber,
      itemName: p.routeAbbrev.isEmpty ? desc : '$desc - ${p.routeAbbrev}',
      customerFirstName: ctx.customerFirstName,
      dueAt: ctx.dueAt,
      careLevelCode: p.careLevel,
    );
  }
}

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// "12 Dec" — short, locale-free, fits a 40 mm label.
String shortDueDate(DateTime d) => '${d.day} ${_months[d.month - 1]}';
