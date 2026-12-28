/// How a service's level badges are drawn (admin → Care levels → Badge
/// style; GET /api/services `badgeStyle`): a diagonal corner [ribbon], a
/// small [label] chip next to the name, or hidden ([none]).
enum CareBadgeStyle {
  ribbon,
  label,
  none;

  /// Unknown or missing (older servers) → [ribbon].
  static CareBadgeStyle parse(Object? raw) {
    switch (raw?.toString().trim().toLowerCase()) {
      case 'label':
        return CareBadgeStyle.label;
      case 'none':
        return CareBadgeStyle.none;
      default:
        return CareBadgeStyle.ribbon;
    }
  }
}

/// One line of what a care level includes ("Steam press" ✓) or doesn't
/// ("Hangers" ✗). Comes from GET /api/services careLevels[].features.
class CareLevelFeature {
  final String label;
  final bool included;
  const CareLevelFeature(this.label, this.included);

  static List<CareLevelFeature> listFrom(Object? json) {
    if (json is! List) return const [];
    return [
      for (final f in json)
        if (f is Map && (f['label'] as String? ?? '').trim().isNotEmpty)
          CareLevelFeature(
            (f['label'] as String).trim(),
            f['included'] as bool? ?? true,
          ),
    ];
  }

  Map<String, dynamic> toJson() => {'label': label, 'included': included};

  @override
  bool operator ==(Object other) =>
      other is CareLevelFeature &&
      other.label == label &&
      other.included == included;

  @override
  int get hashCode => Object.hash(label, included);
}

/// One care level of a service ("Regular", "Premium", "Premium Express").
/// Everything here comes from GET /api/services — names, benefits, prices,
/// hours, cashback multipliers, the badge and which level is the default.
class CareLevelModel {
  final String id;

  /// "regular" | "premium" | "express" — the key used in
  /// `garmentTypes[].carePrices` and sent back as `careLevel` on orders.
  final String code;
  final String name;
  final String benefits;
  final double priceMultiplier;

  /// null = the standard turnaround (delivery_hours_standard).
  final int? turnaroundHours;
  final double coinMultiplier;
  final bool isDefault;

  /// null = no badge.
  final String? badgeText;
  final int sortOrder;

  /// The service's per-piece rate at this level (items without a garment type).
  final double pricePerPiece;

  /// Cheapest item at this level ("from ₹X").
  final double fromPrice;

  /// What the level includes / doesn't, in display order (may be empty on
  /// older servers: then [benefits] is shown instead).
  final List<CareLevelFeature> features;

  /// Optional before/after picture for the compare sheet.
  final String? imageUrl;

  const CareLevelModel({
    this.id = '',
    required this.code,
    required this.name,
    this.benefits = '',
    this.priceMultiplier = 1,
    this.turnaroundHours,
    this.coinMultiplier = 1,
    this.isDefault = false,
    this.badgeText,
    this.sortOrder = 0,
    this.pricePerPiece = 0,
    this.fromPrice = 0,
    this.features = const [],
    this.imageUrl,
  });

  factory CareLevelModel.fromJson(Map<String, dynamic> json) {
    final badge = (json['badgeText'] as String?)?.trim();
    return CareLevelModel(
      id: json['id']?.toString() ?? '',
      code: (json['code'] as String? ?? '').trim().toLowerCase(),
      name: json['name'] as String? ?? '',
      benefits: json['benefits'] as String? ?? '',
      priceMultiplier: (json['priceMultiplier'] as num?)?.toDouble() ?? 1,
      turnaroundHours: (json['turnaroundHours'] as num?)?.toInt(),
      coinMultiplier: (json['coinMultiplier'] as num?)?.toDouble() ?? 1,
      isDefault: json['isDefault'] as bool? ?? false,
      badgeText: badge == null || badge.isEmpty ? null : badge,
      sortOrder: (json['sortOrder'] as num?)?.toInt() ?? 0,
      pricePerPiece: (json['pricePerPiece'] as num?)?.toDouble() ?? 0,
      fromPrice: (json['fromPrice'] as num?)?.toDouble() ?? 0,
      features: CareLevelFeature.listFrom(json['features']),
      imageUrl:
          (json['imageUrl'] as String?)?.trim().isNotEmpty == true
              ? (json['imageUrl'] as String).trim()
              : null,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'code': code,
    'name': name,
    'benefits': benefits,
    'priceMultiplier': priceMultiplier,
    if (turnaroundHours != null) 'turnaroundHours': turnaroundHours,
    'coinMultiplier': coinMultiplier,
    'isDefault': isDefault,
    if (badgeText != null) 'badgeText': badgeText,
    'sortOrder': sortOrder,
    'pricePerPiece': pricePerPiece,
    'fromPrice': fromPrice,
    if (features.isNotEmpty) 'features': [for (final f in features) f.toJson()],
    if (imageUrl != null) 'imageUrl': imageUrl,
  };

  /// Cashback multiplier (API field `coinMultiplier`, kept for
  /// compatibility): "2×" / "1.5×" above 1, else null.
  String? get coinMultiplierLabel => cashbackMultiplierLabel;

  /// "Double cashback" / "1.5× cashback", or null at 1×.
  String? get cashbackText {
    final l = cashbackMultiplierLabel;
    if (l == null) return null;
    return l == '2×' ? 'Double cashback' : '$l cashback';
  }

  String? get cashbackMultiplierLabel {
    if (coinMultiplier <= 1) return null;
    final whole = coinMultiplier == coinMultiplier.roundToDouble();
    return '${whole ? coinMultiplier.toStringAsFixed(0) : coinMultiplier.toStringAsFixed(1)}×';
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is CareLevelModel && code == other.code;

  @override
  int get hashCode => code.hashCode;
}
