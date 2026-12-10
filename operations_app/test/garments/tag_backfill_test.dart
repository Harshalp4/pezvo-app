import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pezvo_operations/features/garments/data/garment_repository.dart';
import 'package:pezvo_operations/features/garments/data/tag_backfill.dart';
import 'package:pezvo_operations/features/garments/domain/garment_models.dart';

Map<String, dynamic> _p(
  String code, {
  bool verified = false,
  int printCount = 0,
  String? parent,
}) => {
  'id': 'id-$code',
  'pieceCode': code,
  'payload': 'pezvo:v1:piece:${code.hashCode}',
  'orderId': 'o1',
  'orderNumber': 'PZV-1',
  'orderItemId': 'line1',
  'parentPieceId': parent,
  'componentLabel': parent == null ? null : 'Trousers',
  'seq': 1,
  'serviceName': 'Wash + Iron',
  'routeLabel': 'Wash + Iron',
  'routeAbbrev': 'W+I',
  'description': 'Shirt',
  'stage': 'Registered',
  'tagStatus': verified
      ? 'Verified'
      : (printCount > 0 ? 'Printed' : 'NotPrinted'),
  'printCount': printCount,
};

GarmentOrder _order(
  List<Map<String, dynamic>> pieces, {
  int expected = 3,
  bool enrolled = true,
  bool counted = true,
  int qty = 3,
  List<Map<String, dynamic>> discrepancies = const [],
}) => GarmentOrder.fromJson({
  'orderId': 'o1',
  'orderNumber': 'PZV-1',
  'mode': 'optional',
  'enrolled': enrolled,
  'canEnrol': true,
  'countCheckedAt': counted ? '2026-12-08T05:30:00Z' : null,
  'lines': [
    {
      'orderItemId': 'line1',
      'label': 'Shirt',
      'quantity': qty,
      'activePieces': pieces.where((p) => p['parentPieceId'] == null).length,
    },
  ],
  'discrepancies': discrepancies,
  'pieces': pieces,
  'summary': {'expected': expected},
});

void main() {
  group('create tags for orders already at the shop', () {
    test('who can get "Create tags"', () {
      bool can(
        String s, {
        bool handed = true,
        String mode = 'optional',
        bool enrolled = false,
      }) => canBackfillTags(
        enrolled: enrolled,
        wireStatus: s,
        handedOver: handed,
        mode: mode,
      );
      expect(can('InProcess'), isTrue);
      expect(can('AtFacility'), isTrue);
      expect(can('PickedUp'), isTrue);
      expect(can('PickedUp', handed: false), isFalse); // still with rider
      expect(can('Washing'), isFalse); // past intake (server rule)
      expect(can('Ready'), isFalse);
      expect(can('AtFacility', mode: 'off'), isFalse);
      expect(can('AtFacility', enrolled: true), isFalse);
    });

    test('uncounted order: confirms billed counts, then generates', () async {
      final repo = _BackfillRepo(_order([], enrolled: false, counted: false));
      final r = await createMissingTags(repo, 'o1');
      expect(r.ok, isTrue);
      expect(r.created, 3);
      expect(repo.counted, {'line1': 3});
      expect(repo.generated, 1);
    });

    test('already complete: nothing new, still ok', () async {
      final repo = _BackfillRepo(_order([_p('G-A'), _p('G-B'), _p('G-C')]));
      final r = await createMissingTags(repo, 'o1');
      expect(r.ok, isTrue);
      expect(r.created, 0);
      expect(repo.counted, isNull);
    });

    test('open count difference: stops with a clear message', () async {
      final repo = _BackfillRepo(
        _order(
          [],
          enrolled: false,
          discrepancies: [
            {
              'id': 'd',
              'itemLabel': 'Shirt',
              'booked': 3,
              'received': 2,
              'isResolved': false,
            },
          ],
        ),
      );
      final r = await createMissingTags(repo, 'o1');
      expect(r.ok, isFalse);
      expect(r.message, contains('count difference'));
      expect(repo.generated, 0);
    });
  });
}

class _BackfillRepo extends GarmentRepository {
  GarmentOrder order;
  Map<String, int>? counted;
  int generated = 0;
  _BackfillRepo(this.order) : super(Dio());

  @override
  Future<GarmentOrder> getOrder(String orderId) async => order;

  @override
  Future<GarmentOrder> recordCount(
    String orderId,
    Map<String, int> received, {
    String? note,
  }) async {
    counted = received;
    return order = _order([], enrolled: false);
  }

  @override
  Future<GarmentOrder> generate(String orderId) async {
    generated++;
    return order = _order([_p('G-A'), _p('G-B'), _p('G-C')]);
  }
}
