import 'package:flutter_test/flutter_test.dart';
import 'package:pezvo_app/features/home/presentation/providers/home_provider.dart';
import 'package:pezvo_app/features/services/domain/models/price_offer_model.dart';
import 'package:pezvo_app/features/services/domain/models/service_model.dart';

String day(int addDays) {
  final ist = DateTime.now().toUtc().add(const Duration(minutes: 330));
  final d = DateTime(ist.year, ist.month, ist.day).add(Duration(days: addDays));
  return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

Map<String, dynamic> offer({
  num value = 25,
  String kind = 'percent',
  int from = -1,
  int to = 5,
  List<String> levels = const [],
  List<String> items = const [],
}) => {
  'id': 'o1',
  'name': 'New Year sale',
  'levels': levels,
  'garmentIds': items,
  'kind': kind,
  'value': value,
  'starts': day(from),
  'ends': day(to),
  'badge': '25% OFF',
};

Map<String, dynamic> ironing(List<Map<String, dynamic>> offers) => {
  'id': 'sp',
  'name': 'Steam Press',
  'pricePerPiece': 19,
  'careLevelsEnabled': true,
  'careLevels': [
    {
      'id': 'r',
      'code': 'regular',
      'name': 'Regular',
      'priceMultiplier': 1,
      'fromPrice': 15,
    },
    {
      'id': 'p',
      'code': 'premium',
      'name': 'Premium',
      'priceMultiplier': 1.15,
      'isDefault': true,
      'fromPrice': 22,
    },
  ],
  'garmentTypes': [
    {
      'id': 'shirt',
      'serviceId': 'sp',
      'name': 'Shirt',
      'priceOverride': 19,
      'carePrices': {'regular': 15, 'premium': 22},
    },
  ],
  'offers': offers,
};

void main() {
  test('offer price is rounded down; list price stays the crossed price', () {
    final s = ServiceModel.fromJson(ironing([offer()]));
    final shirt = s.garmentTypes.single;
    expect(s.listPriceAt(shirt, 'premium'), 22);
    expect(s.priceAt(shirt, 'premium'), 16); // 16.5 → 16
    expect(s.priceAt(shirt, 'regular'), 11); // 11.25 → 11
    expect(s.offerAt(shirt, 'premium')?.badge, '25% OFF');
  });

  test('ended or future offers never lower the price (cached data)', () {
    for (final o in [offer(from: -10, to: -1), offer(from: 2, to: 9)]) {
      final s = ServiceModel.fromJson(ironing([o]));
      expect(s.priceAt(s.garmentTypes.single, 'premium'), 22);
      expect(s.offerAt(s.garmentTypes.single, 'premium'), isNull);
    }
  });

  test('level-limited offer only touches that level', () {
    final s = ServiceModel.fromJson(
      ironing([
        offer(levels: ['premium']),
      ]),
    );
    expect(s.priceAt(s.garmentTypes.single, 'premium'), 16);
    expect(s.priceAt(s.garmentTypes.single, 'regular'), 15);
  });

  test('cached services keep their offers through toJson', () {
    final s = ServiceModel.fromJson(ironing([offer()]));
    final again = ServiceModel.fromJson(s.toJson());
    expect(again.priceAt(again.garmentTypes.single, 'premium'), 16);
  });

  test('flat offer and the one-rupee floor', () {
    const o = PriceOfferModel(
      id: 'f',
      name: 'f',
      kind: 'flat',
      value: 5,
      starts: '',
      ends: '',
      badge: '',
    );
    expect(o.priceAfter(22), 17);
    expect(
      const PriceOfferModel(
        id: 'f',
        name: 'f',
        kind: 'flat',
        value: 50,
        starts: '',
        ends: '',
        badge: '',
      ).priceAfter(22),
      1,
    );
  });

  test(
    'home tile shows the offer "from" price with the crossed list price',
    () {
      final tile = ServiceItem.fromJson(ironing([offer()]));
      expect(tile.startingPrice, 16);
      expect(tile.wasLabel, '\u{20B9}22');
      expect(tile.offerBadge, '25% OFF');
      final item = ServiceItem.fromJson(
        ironing([
          offer(items: ['shirt']),
        ]),
      );
      expect(
        item.wasLabel,
        isNull,
        reason: 'item-only offers do not change a "from" price',
      );
    },
  );
}
