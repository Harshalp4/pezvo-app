import 'care_level_model.dart';
import 'garment_type_model.dart';
import 'service_treatment_model.dart';

class ServiceModel {
  final String id;
  final String name;
  final String description;
  final String category;
  final double pricePerPiece;
  final String? iconUrl;
  final String? emoji;
  final bool isActive;
  final int sortOrder;
  final List<GarmentTypeModel> garmentTypes;
  final List<ServiceTreatmentModel> treatments;

  /// Customer-facing name ("Ironing (Steam Press)"). Show [label]; keep
  /// matching logic on [name].
  final String? displayName;
  final bool careLevelsEnabled;

  /// Care levels (Regular / Premium / Premium Express). Empty when off.
  final List<CareLevelModel> careLevels;

  /// How the levels' badges are drawn (ribbon / label / none).
  final CareBadgeStyle badgeStyle;

  const ServiceModel({
    required this.id,
    required this.name,
    required this.description,
    required this.category,
    required this.pricePerPiece,
    this.iconUrl,
    this.emoji,
    required this.isActive,
    required this.sortOrder,
    required this.garmentTypes,
    this.treatments = const [],
    this.displayName,
    this.careLevelsEnabled = false,
    this.careLevels = const [],
    this.badgeStyle = CareBadgeStyle.ribbon,
  });

  bool get hasTreatments => treatments.isNotEmpty;

  /// What customers see: displayName when set, else name.
  String get label {
    final d = displayName?.trim();
    return d == null || d.isEmpty ? name : d;
  }

  /// True when this service is priced per care level.
  bool get hasCareLevels => careLevelsEnabled && careLevels.isNotEmpty;

  /// Levels in display order (sortOrder).
  List<CareLevelModel> get sortedCareLevels =>
      [...careLevels]..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));

  /// The level marked isDefault, else the first one. null without levels.
  CareLevelModel? get defaultCareLevel {
    if (!hasCareLevels) return null;
    return careLevels.where((l) => l.isDefault).firstOrNull ??
        sortedCareLevels.first;
  }

  /// The level with [code], else the default one. null without levels.
  CareLevelModel? careLevelOrDefault(String? code) {
    if (!hasCareLevels) return null;
    if (code != null) {
      final hit = careLevels.where((l) => l.code == code).firstOrNull;
      if (hit != null) return hit;
    }
    return defaultCareLevel;
  }

  /// Plain price of one item (no care level): its own price, else the
  /// service's base price.
  double legacyPrice(GarmentTypeModel g) => g.priceOverride ?? pricePerPiece;

  /// Price of one [g] at the care level [code] (the default level when null).
  /// Services without care levels keep the plain price.
  double priceAt(GarmentTypeModel g, String? code) {
    final level = careLevelOrDefault(code);
    if (level == null) return legacyPrice(g);
    final listed = g.carePrices?[level.code];
    if (listed != null) return listed;
    // No garment type (the service itself as the item): the level's rate.
    if ((g.id == id || garmentTypes.isEmpty) && level.pricePerPiece > 0) {
      return level.pricePerPiece;
    }
    return (legacyPrice(g) * level.priceMultiplier).roundToDouble();
  }

  factory ServiceModel.fromJson(Map<String, dynamic> json) {
    final rawGarments = json['garmentTypes'] as List<dynamic>? ?? [];
    final rawTreatments = json['treatments'] as List<dynamic>? ?? [];
    final rawLevels = json['careLevels'] as List<dynamic>? ?? [];
    return ServiceModel(
      id: json['id'] as String? ?? json['_id'] as String? ?? '',
      name: json['name'] as String? ?? '',
      description: json['description'] as String? ?? '',
      category: json['category'] as String? ?? '',
      pricePerPiece: (json['pricePerPiece'] as num?)?.toDouble() ?? 0.0,
      iconUrl: json['iconUrl'] as String?,
      emoji: json['emoji'] as String?,
      isActive: json['isActive'] as bool? ?? true,
      sortOrder: json['sortOrder'] as int? ?? 0,
      garmentTypes:
          rawGarments
              .whereType<Map<String, dynamic>>()
              .map(GarmentTypeModel.fromJson)
              .toList(),
      treatments:
          rawTreatments
              .whereType<Map<String, dynamic>>()
              .map(ServiceTreatmentModel.fromJson)
              .toList(),
      displayName: json['displayName'] as String?,
      careLevelsEnabled: json['careLevelsEnabled'] as bool? ?? false,
      careLevels:
          rawLevels
              .whereType<Map<String, dynamic>>()
              .map(CareLevelModel.fromJson)
              .where((l) => l.code.isNotEmpty)
              .toList(),
      badgeStyle: CareBadgeStyle.parse(json['badgeStyle']),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'description': description,
      'category': category,
      'pricePerPiece': pricePerPiece,
      if (iconUrl != null) 'iconUrl': iconUrl,
      if (emoji != null) 'emoji': emoji,
      'isActive': isActive,
      'sortOrder': sortOrder,
      'garmentTypes': garmentTypes.map((g) => g.toJson()).toList(),
      if (treatments.isNotEmpty)
        'treatments': treatments.map((t) => t.toJson()).toList(),
      if (displayName != null) 'displayName': displayName,
      if (careLevelsEnabled) 'careLevelsEnabled': true,
      if (careLevels.isNotEmpty)
        'careLevels': careLevels.map((l) => l.toJson()).toList(),
      if (careLevels.isNotEmpty) 'badgeStyle': badgeStyle.name,
    };
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ServiceModel &&
          runtimeType == other.runtimeType &&
          id == other.id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() =>
      'ServiceModel(id: $id, name: $name, category: $category)';
}
