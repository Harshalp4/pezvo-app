import 'package:flutter_test/flutter_test.dart';
import 'package:pezvo_operations/features/lookup/data/lookup_repository.dart';
import 'package:pezvo_operations/features/lookup/domain/lookup_models.dart';

Map<String, dynamic> _piece(
  String id,
  String code, {
  bool match = false,
  bool voided = false,
  String? scannedIn,
  String? packed,
}) => {
  'id': id,
  'pieceCode': code,
  'label': 'Shirt · Wash + Iron',
  'serviceName': 'Wash + Iron',
  'garmentTypeName': 'Shirt',
  'colour': 'Blue',
  'stage': voided ? 'Voided' : 'Received',
  'isVoided': voided,
  'voidReason': voided ? 'Torn label' : null,
  'photoUrls': ['https://x/p.jpg?sig=1'],
  'scannedInAt': scannedIn,
  'scannedInByName': scannedIn == null ? null : 'Asha',
  'packedAt': packed,
  'isMatch': match,
};

Map<String, dynamic> _found({List<Map<String, dynamic>>? pieces}) => {
  'outcome': 'found',
  'found': true,
  'message': 'Garment G-BBBBBB belongs to order PZV-20261220-0010.',
  'matched': {'kind': 'piece', 'code': 'G-BBBBBB', 'pieceId': 'b'},
  'order': {
    'id': 'o1',
    'orderNumber': 'PZV-20261220-0010',
    'status': 'InProcess',
    'statusLabel': 'Washing',
    'pickupDate': '2026-12-20',
    'slotStart': '09:00',
    'slotEnd': '11:00',
    'careKind': 'premium',
    'totalAmount': 349.5,
    'paymentStatus': 'Pending',
    'customerName': 'Ravi',
    'customerPhone': '+919999999999',
    'garmentTrackingEnabled': true,
    'itemCount': 3,
  },
  'lines': [
    {
      'id': 'l1',
      'label': 'Shirt · Wash + Iron',
      'quantity': 3,
      'taggedCount': 2,
      'pricePerPiece': 40,
      'subtotal': 120,
      'careLevel': 'premium',
    },
  ],
  'pieces':
      pieces ??
      [
        _piece('v', 'G-VVVVVV', voided: true),
        _piece('a', 'G-AAAAAA', scannedIn: '2026-12-20T05:00:00Z'),
        _piece(
          'b',
          'G-BBBBBB',
          match: true,
          scannedIn: '2026-12-20T05:01:00Z',
          packed: '2026-12-20T08:00:00Z',
        ),
      ],
  'shoeItems': [
    {
      'key': 'pair1',
      'label': 'Shoe pair 1',
      'photoUrls': ['https://x/s.jpg'],
    },
  ],
  'pickupPhotoUrls': ['https://x/pick.jpg'],
  'timeline': [
    {
      'at': '2026-12-20T08:00:00Z',
      'title': 'Packed',
      'pieceCode': 'G-BBBBBB',
      'actorName': 'Asha',
    },
  ],
};

void main() {
  group('LookupResult.fromJson', () {
    test('parses a full found result', () {
      final r = LookupResult.fromJson(_found());
      expect(r.found, isTrue);
      expect(r.matched!.isPiece, isTrue);
      expect(r.order!.orderNumber, 'PZV-20261220-0010');
      expect(r.order!.statusLabel, 'Washing');
      expect(r.order!.careKind, 'premium');
      expect(r.order!.totalAmount, 349.5);
      expect(r.order!.slotText, '20 Dec, 09:00–11:00');
      expect(r.order!.paymentText, 'Not paid yet');
      expect(r.lines.single.taggedCount, 2);
      expect(r.pieces, hasLength(3));
      expect(r.pieces[1].scannedInByName, 'Asha');
      expect(r.pieces[1].scannedInAt, isNotNull);
      expect(r.shoeItems.single.photoUrls, ['https://x/s.jpg']);
      expect(r.pickupPhotoUrls, ['https://x/pick.jpg']);
      expect(r.timeline.single.pieceCode, 'G-BBBBBB');
    });

    test('tolerates missing and wrongly typed fields', () {
      final r = LookupResult.fromJson({
        'outcome': 'found',
        'order': {'id': 'o', 'orderNumber': 'PZV-1', 'totalAmount': '120'},
        'pieces': [
          {'id': 'p', 'pieceCode': 'G-AAAAA', 'photoUrls': null, 'isMatch': 1},
          'garbage',
        ],
        'lines': null,
        'timeline': 'oops',
      });
      expect(r.found, isTrue);
      expect(r.order!.customerName, 'Customer');
      expect(r.order!.totalAmount, 120);
      expect(r.order!.slotText, isNull);
      expect(r.pieces.single.photoUrls, isEmpty);
      expect(r.pieces.single.isMatch, isFalse);
      expect(r.lines, isEmpty);
      expect(r.timeline, isEmpty);
      expect(r.matchedPiece, isNull);
    });

    test('not found / not yours carry only a message', () {
      final nf = LookupResult.fromJson({
        'outcome': 'not_found',
        'message': 'No order or garment has this code.',
      });
      expect(nf.found, isFalse);
      expect(nf.message, 'No order or garment has this code.');
      final ny = LookupResult.fromJson({
        'outcome': 'not_yours',
        'message': "This order isn't one of your jobs.",
      });
      expect(ny.found, isFalse);
      expect(ny.order, isNull);
      // Empty map: still safe, with a plain message.
      final empty = LookupResult.fromJson({});
      expect(empty.found, isFalse);
      expect(empty.message, isNotEmpty);
    });
  });

  group('highlighting', () {
    test('scanned piece comes first, voided last, others keep order', () {
      final r = LookupResult.fromJson(_found());
      expect(r.matchedPiece!.pieceCode, 'G-BBBBBB');
      expect(r.sortedPieces.map((p) => p.pieceCode).toList(), [
        'G-BBBBBB',
        'G-AAAAAA',
        'G-VVVVVV',
      ]);
    });

    test('falls back to matched.pieceId when no piece is flagged', () {
      final r = LookupResult.fromJson(
        _found(pieces: [_piece('a', 'G-AAAAAA'), _piece('b', 'G-BBBBBB')]),
      );
      expect(r.matchedPiece!.id, 'b');
      expect(r.sortedPieces.first.id, 'b');
    });

    test('order scan has no highlighted piece', () {
      final j = _found(pieces: [_piece('a', 'G-AAAAAA')])
        ..['matched'] = {'kind': 'order', 'code': 'PZV-20261220-0010'};
      final r = LookupResult.fromJson(j);
      expect(r.matchedPiece, isNull);
      expect(r.sortedPieces.single.id, 'a');
    });

    test('voided scanned piece is still the match', () {
      final r = LookupResult.fromJson(
        _found(pieces: [_piece('v', 'G-VVVVVV', voided: true, match: true)]),
      );
      expect(r.matchedPiece!.isVoided, isTrue);
      expect(r.matchedPiece!.voidReason, 'Torn label');
      expect(r.progressText, 'Every tag on this order was voided.');
    });

    test('progress counts only active garments', () {
      final r = LookupResult.fromJson(_found());
      expect(
        r.progressText,
        '2 of 2 scanned in · 1 of 2 packed · 0 of 2 handed over',
      );
    });
  });

  test('riders use their own route, everyone else the facility one', () {
    expect(LookupRepository.pathFor(rider: true), '/api/riders/me/lookup');
    expect(LookupRepository.pathFor(rider: false), '/api/facility/lookup');
  });
}
