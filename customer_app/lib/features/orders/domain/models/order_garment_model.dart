/// One garment tagged at intake (GET /api/orders/{id} `garments[]`): its
/// piece code, what it is, notes and photos.
class OrderGarment {
  final String id;

  /// "G-7KQ2M", the tag on the garment.
  final String pieceCode;

  /// "Shirt".
  final String label;

  /// Part of a set ("Jacket" of a suit), when it is one.
  final String? componentLabel;
  final String? colour;
  final String? description;
  final String? careNotes;

  /// Marks / damage noted at intake.
  final String? conditionNotes;
  final String? careLevelCode;

  /// Signed https URLs.
  final List<String> photoUrls;

  const OrderGarment({
    required this.id,
    this.pieceCode = '',
    this.label = '',
    this.componentLabel,
    this.colour,
    this.description,
    this.careNotes,
    this.conditionNotes,
    this.careLevelCode,
    this.photoUrls = const [],
  });

  static String? _s(Object? v) {
    if (v == null) return null;
    final s = v.toString().trim();
    return s.isEmpty ? null : s;
  }

  /// null for anything that isn't a garment object.
  static OrderGarment? tryParse(Object? json) {
    if (json is! Map) return null;
    final photos = json['photoUrls'];
    final id = _s(json['id']) ?? _s(json['pieceCode']);
    if (id == null) return null;
    return OrderGarment(
      id: id,
      pieceCode: _s(json['pieceCode']) ?? '',
      label: _s(json['label']) ?? '',
      componentLabel: _s(json['componentLabel']),
      colour: _s(json['colour']) ?? _s(json['color']),
      description: _s(json['description']),
      careNotes: _s(json['careNotes']),
      conditionNotes: _s(json['conditionNotes']),
      careLevelCode: _s(json['careLevelCode'])?.toLowerCase(),
      photoUrls: [
        if (photos is List)
          for (final p in photos)
            if (_s(p) case final url? when url.startsWith('http')) url,
      ],
    );
  }

  static List<OrderGarment> listFrom(Object? json) => [
    if (json is List)
      for (final g in json)
        if (tryParse(g) case final garment?) garment,
  ];

  /// "Jacket (Suit)" style title: the label with its component.
  String get title {
    final name = label.isEmpty ? 'Garment' : label;
    final part = componentLabel;
    if (part == null || part.toLowerCase() == name.toLowerCase()) return name;
    return '$name · $part';
  }
}
