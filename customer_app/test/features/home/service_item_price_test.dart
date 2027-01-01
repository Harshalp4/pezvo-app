import 'package:flutter_test/flutter_test.dart';
import 'package:pezvo_app/features/home/presentation/providers/home_provider.dart';

void main() {
  group('ServiceItem "from" price', () {
    test('uses the cheapest active item, like the Services screen', () {
      final item = ServiceItem.fromJson({
        'id': 'dc',
        'name': 'Dry Clean',
        'pricePerPiece': 79,
        'garmentTypes': [
          {'name': 'Shirt', 'priceOverride': 79},
          {'name': 'Blouse / Top', 'priceOverride': 49},
          {'name': 'Hidden', 'priceOverride': 9, 'isActive': false},
          {'name': 'Tie', 'priceOverride': null},
        ],
      });
      expect(item.startingPrice, 49);
    });

    test('care levels still use the default level from price', () {
      final item = ServiceItem.fromJson({
        'id': 'sp',
        'name': 'Steam Press',
        'pricePerPiece': 19,
        'careLevelsEnabled': true,
        'careLevels': [
          {'code': 'regular', 'fromPrice': 15},
          {'code': 'premium', 'fromPrice': 22, 'isDefault': true},
        ],
        'garmentTypes': [
          {'name': 'Shirt', 'priceOverride': 19},
        ],
      });
      expect(item.startingPrice, 22);
    });

    test('no items falls back to the service price', () {
      final item = ServiceItem.fromJson({
        'id': 'x',
        'name': 'Shoes',
        'pricePerPiece': 249,
      });
      expect(item.startingPrice, 249);
    });
  });
}
