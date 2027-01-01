import 'package:flutter_test/flutter_test.dart';
import 'package:pezvo_app/features/home/presentation/widgets/price_ticker.dart';
import 'package:pezvo_app/features/services/domain/models/service_model.dart';

ServiceModel svc(String id, String name, int order, List<List<Object>> g) =>
    ServiceModel.fromJson({
      'id': id,
      'name': name,
      'pricePerPiece': 20,
      'sortOrder': order,
      'garmentTypes': [
        for (var i = 0; i < g.length; i++)
          {
            'id': '$id-${g[i][0]}',
            'serviceId': id,
            'name': g[i][0],
            'priceOverride': g[i][1],
            'sortOrder': i,
          },
      ],
    });

void main() {
  final services = [
    svc('dc', 'Dry Clean', 1, [
      ['Shirt', 79],
      ['Saree', 169],
    ]),
    svc('sp', 'Steam Press', 0, [
      ['Shirt', 15],
      ['Pant', 15],
    ]),
  ];

  test('follows the admin list and its order', () {
    final items = resolvePriceItems(
      services,
      'Saree @ Dry Clean, Shirt @ Steam Press\nUnknown thing',
    );
    expect(items.map((i) => i.garment.id), ['dc-Saree', 'sp-Shirt']);
  });

  test('item without a service uses the first service (by order)', () {
    final items = resolvePriceItems(services, 'shirt');
    expect(items.single.garment.id, 'sp-Shirt');
  });

  test('empty list: one item from each service', () {
    final items = resolvePriceItems(services, '');
    expect(items.map((i) => i.garment.id), ['sp-Shirt', 'dc-Shirt']);
  });
}
