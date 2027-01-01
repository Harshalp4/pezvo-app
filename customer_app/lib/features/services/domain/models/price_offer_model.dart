/// A live price offer on a service (Admin → Price offers), as sent inside
/// /api/services. Same rules as the server (PriceOfferRules): the crossed
/// price is the real list price, the offer price is rounded down to the
/// rupee, one offer per item (lower price wins), dates inclusive in India time.
class PriceOfferModel {
  final String id;
  final String name;
  final List<String> levels;
  final List<String> garmentIds;
  final String kind; // percent | flat
  final double value;
  final String starts;
  final String ends;
  final String badge;

  const PriceOfferModel({
    required this.id,
    required this.name,
    this.levels = const [],
    this.garmentIds = const [],
    this.kind = 'percent',
    required this.value,
    required this.starts,
    required this.ends,
    required this.badge,
  });

  factory PriceOfferModel.fromJson(Map<String, dynamic> j) => PriceOfferModel(
    id: j['id']?.toString() ?? '',
    name: j['name'] as String? ?? '',
    levels: [
      for (final l in j['levels'] as List<dynamic>? ?? const []) l.toString(),
    ],
    garmentIds: [
      for (final g in j['garmentIds'] as List<dynamic>? ?? const [])
        g.toString(),
    ],
    kind: j['kind'] as String? ?? 'percent',
    value: (j['value'] as num?)?.toDouble() ?? 0,
    starts: j['starts'] as String? ?? '',
    ends: j['ends'] as String? ?? '',
    badge: j['badge'] as String? ?? '',
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'levels': levels,
    'garmentIds': garmentIds,
    'kind': kind,
    'value': value,
    'starts': starts,
    'ends': ends,
    'badge': badge,
  };

  /// Last day as a date ("31 Jan"), for "Offer ends 31 Jan".
  DateTime? get endDate => DateTime.tryParse(ends);

  /// Inside its dates today (India time). A cached offer past its end date
  /// never lowers a price, so the app never shows less than the bill.
  bool isLive([DateTime? now]) {
    final s = DateTime.tryParse(starts);
    final e = DateTime.tryParse(ends);
    if (s == null || e == null || value <= 0) return false;
    final ist = (now ?? DateTime.now()).toUtc().add(
      const Duration(minutes: 330),
    );
    final today = DateTime(ist.year, ist.month, ist.day);
    return !today.isBefore(s) && !today.isAfter(e);
  }

  bool covers(String? garmentId, String? levelCode) {
    if (garmentIds.isNotEmpty &&
        (garmentId == null || !garmentIds.contains(garmentId))) {
      return false;
    }
    if (levels.isNotEmpty &&
        (levelCode == null || !levels.contains(levelCode))) {
      return false;
    }
    return true;
  }

  double priceAfter(double list) {
    final p =
        (kind == 'flat' ? list - value : list * (100 - value) / 100)
            .floorToDouble();
    return p < 1 ? (list < 1 ? list : 1) : p;
  }
}
