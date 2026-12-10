// Care levels (Regular / Premium / Premium Express) for services that have
// them (only ironing today). Names, prices, hours and the default all come
// from GET /api/services; the only things fixed in the app are the short tag
// text per level code and its colours (see care_level_tag.dart).

/// Short tag text for a level code ("regular" -> "REGULAR"). Null when the
/// order/item has no level (older orders) or the code is unknown-empty.
String? careLevelTagText(String? code) {
  final c = code?.trim().toLowerCase();
  if (c == null || c.isEmpty) return null;
  switch (c) {
    case 'regular':
      return 'REGULAR';
    case 'premium':
      return 'PREMIUM';
    case 'express':
      return 'EXPRESS';
    default:
      return c.toUpperCase();
  }
}

String? normalizeCareLevelCode(dynamic v) {
  if (v == null) return null;
  final s = v.toString().trim().toLowerCase();
  return s.isEmpty ? null : s;
}

/// One level of a service, from ServiceDto.careLevels[].
class CareLevel {
  final String code;
  final String name;
  final String? benefits;
  final int? turnaroundHours;
  final bool isDefault;
  final String? badgeText;
  final int sortOrder;

  /// Per-piece rate at this level for items without a garment type.
  final double? pricePerPiece;
  final double? fromPrice;

  const CareLevel({
    required this.code,
    required this.name,
    this.benefits,
    this.turnaroundHours,
    this.isDefault = false,
    this.badgeText,
    this.sortOrder = 0,
    this.pricePerPiece,
    this.fromPrice,
  });

  factory CareLevel.fromJson(Map<String, dynamic> json) {
    final code = normalizeCareLevelCode(json['code']) ?? '';
    return CareLevel(
      code: code,
      name: json['name']?.toString() ?? careLevelTagText(code) ?? code,
      benefits: json['benefits'] as String?,
      turnaroundHours: (json['turnaroundHours'] as num?)?.toInt(),
      isDefault: json['isDefault'] as bool? ?? false,
      badgeText: json['badgeText'] as String?,
      sortOrder: (json['sortOrder'] as num?)?.toInt() ?? 0,
      pricePerPiece: (json['pricePerPiece'] as num?)?.toDouble(),
      fromPrice: (json['fromPrice'] as num?)?.toDouble(),
    );
  }
}

/// Care-level view of one ServiceDto (raw catalogue map). All fields are
/// optional so older API responses (no care fields) still work: such a
/// service simply has no levels and prices plainly.
class CareService {
  final String id;
  final String name;
  final String? displayName;
  final double pricePerPiece;
  final List<CareLevel> levels;

  /// garmentTypeId -> { levelCode -> final price }.
  final Map<String, Map<String, double>> carePrices;

  /// garmentTypeId -> plain price (priceOverride ?? service price).
  final Map<String, double> plainPrices;

  const CareService({
    required this.id,
    required this.name,
    this.displayName,
    this.pricePerPiece = 0,
    this.levels = const [],
    this.carePrices = const {},
    this.plainPrices = const {},
  });

  bool get hasLevels => levels.isNotEmpty;
  String get label => displayName ?? name;

  CareLevel? level(String? code) {
    final c = normalizeCareLevelCode(code);
    if (c == null) return null;
    for (final l in levels) {
      if (l.code == c) return l;
    }
    return null;
  }

  CareLevel? get defaultLevel {
    for (final l in levels) {
      if (l.isDefault) return l;
    }
    return levels.isEmpty ? null : levels.first;
  }

  /// Plain/legacy price for a garment type (or the service rate).
  double plainPrice(String? garmentTypeId) =>
      (garmentTypeId == null ? null : plainPrices[garmentTypeId]) ??
      pricePerPiece;

  /// Price of one piece at [levelCode]. Falls back to the plain price when
  /// the service has no levels, no level is given, or the API sent no price
  /// for that level.
  double priceFor(String? garmentTypeId, String? levelCode) {
    final lvl = hasLevels ? level(levelCode) : null;
    if (lvl == null) return plainPrice(garmentTypeId);
    if (garmentTypeId != null) {
      final p = carePrices[garmentTypeId]?[lvl.code];
      if (p != null) return p;
    }
    return lvl.pricePerPiece ?? plainPrice(garmentTypeId);
  }

  factory CareService.fromJson(Map<String, dynamic> json) {
    final servicePrice = (json['pricePerPiece'] as num?)?.toDouble() ?? 0;
    final enabled = json['careLevelsEnabled'] as bool?;
    final levels = <CareLevel>[
      for (final e in (json['careLevels'] as List<dynamic>? ?? const []))
        if (e is Map<String, dynamic>) CareLevel.fromJson(e),
    ]..removeWhere((l) => l.code.isEmpty);
    levels.sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    final carePrices = <String, Map<String, double>>{};
    final plainPrices = <String, double>{};
    for (final g in (json['garmentTypes'] as List<dynamic>? ?? const [])) {
      if (g is! Map<String, dynamic>) continue;
      final gid = g['id']?.toString();
      if (gid == null || gid.isEmpty) continue;
      plainPrices[gid] =
          (g['priceOverride'] as num?)?.toDouble() ?? servicePrice;
      final cp = g['carePrices'];
      if (cp is Map) {
        final m = <String, double>{};
        cp.forEach((k, v) {
          final code = normalizeCareLevelCode(k);
          if (code != null && v is num) m[code] = v.toDouble();
        });
        if (m.isNotEmpty) carePrices[gid] = m;
      }
    }
    final rawDisplay = json['displayName']?.toString().trim();
    return CareService(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? 'Service',
      displayName: rawDisplay == null || rawDisplay.isEmpty ? null : rawDisplay,
      pricePerPiece: servicePrice,
      levels: enabled == false ? const [] : levels,
      carePrices: carePrices,
      plainPrices: plainPrices,
    );
  }
}

/// The whole catalogue (GET /api/services) indexed by service id.
class CareCatalog {
  final Map<String, CareService> services;
  const CareCatalog(this.services);

  factory CareCatalog.fromServices(List<Map<String, dynamic>> raw) {
    final map = <String, CareService>{};
    for (final s in raw) {
      final cs = CareService.fromJson(s);
      if (cs.id.isNotEmpty) map[cs.id] = cs;
    }
    return CareCatalog(map);
  }

  CareService? operator [](String? serviceId) =>
      serviceId == null ? null : services[serviceId];

  bool get anyLevels => services.values.any((s) => s.hasLevels);

  /// First service that has levels (used to describe an order-level choice).
  CareService? get levelledService {
    for (final s in services.values) {
      if (s.hasLevels) return s;
    }
    return null;
  }

  /// Levels offered across levelled services (first levelled service wins;
  /// today that's only ironing).
  List<CareLevel> get levels => levelledService?.levels ?? const [];

  bool serviceHasLevels(String? serviceId) => this[serviceId]?.hasLevels ?? false;

  /// Price of one piece. For services with levels and a [levelCode], the
  /// level price; otherwise the plain price. [fallback] is used when the
  /// service isn't in the catalogue.
  double price({
    required String serviceId,
    String? garmentTypeId,
    String? levelCode,
    double fallback = 0,
  }) {
    final s = this[serviceId];
    if (s == null) return fallback;
    return s.priceFor(garmentTypeId, levelCode);
  }
}

/// Level a line is priced/sent at. Services without levels: always null.
/// When the level was switched for the whole order ([orderLevelOverride]
/// non-null) it wins; otherwise the line keeps its own booked level, else
/// the order's level.
String? effectiveLineLevel({
  required CareCatalog catalog,
  required String serviceId,
  String? lineLevel,
  String? orderLevel,
  String? orderLevelOverride,
}) {
  if (!catalog.serviceHasLevels(serviceId)) return null;
  return normalizeCareLevelCode(orderLevelOverride) ??
      normalizeCareLevelCode(lineLevel) ??
      normalizeCareLevelCode(orderLevel);
}

/// A counted line for pricing previews.
class CareLine {
  final String serviceId;
  final String? garmentTypeId;
  final int quantity;

  /// Level this line is priced at (null = plain price).
  final String? levelCode;

  /// Price used when the service isn't in the catalogue, or for lines
  /// without a level (keeps the booked price of older orders).
  final double fallbackPrice;

  const CareLine({
    required this.serviceId,
    this.garmentTypeId,
    required this.quantity,
    this.levelCode,
    this.fallbackPrice = 0,
  });
}

/// Unit price of [line]. With [atLevel], levelled services are priced at
/// that level instead (for "Switch to Regular · ₹229" previews).
double careUnitPrice(CareCatalog catalog, CareLine line, {String? atLevel}) {
  final service = catalog[line.serviceId];
  if (service == null) return line.fallbackPrice;
  final level = service.hasLevels
      ? (normalizeCareLevelCode(atLevel) ?? normalizeCareLevelCode(line.levelCode))
      : null;
  if (level == null || service.level(level) == null) {
    // No level: plain price as today (booked price when we have one).
    return line.fallbackPrice > 0
        ? line.fallbackPrice
        : service.plainPrice(line.garmentTypeId);
  }
  return service.priceFor(line.garmentTypeId, level);
}

/// Total of [lines]; see [careUnitPrice] for [atLevel].
double careTotal(
  CareCatalog catalog,
  Iterable<CareLine> lines, {
  String? atLevel,
}) {
  double total = 0;
  for (final l in lines) {
    total += l.quantity * careUnitPrice(catalog, l, atLevel: atLevel);
  }
  return total;
}

/// Builds an items PATCH / counter-order line. Lines of levelled services
/// carry [levelCode] when one is set; others never carry a level.
Map<String, dynamic> careItemPayload({
  required CareCatalog catalog,
  required String serviceId,
  String? garmentTypeId,
  String? serviceTreatmentId,
  required int quantity,
  String? levelCode,
}) {
  final level = catalog.serviceHasLevels(serviceId)
      ? normalizeCareLevelCode(levelCode)
      : null;
  return {
    'serviceId': serviceId,
    'garmentTypeId': garmentTypeId,
    'serviceTreatmentId': ?serviceTreatmentId,
    'quantity': quantity,
    'careLevel': ?level,
  };
}
