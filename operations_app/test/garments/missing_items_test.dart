import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pezvo_operations/core/theme/app_theme.dart';
import 'package:pezvo_operations/features/facility/domain/models/facility_order_model.dart';
import 'package:pezvo_operations/features/garments/domain/garment_check.dart';
import 'package:pezvo_operations/features/garments/domain/garment_models.dart';
import 'package:pezvo_operations/features/garments/domain/missing_items.dart';
import 'package:pezvo_operations/features/garments/domain/tag_check.dart';
import 'package:pezvo_operations/features/garments/presentation/screens/garment_check_screen.dart';
import 'package:pezvo_operations/features/garments/presentation/widgets/garment_ui.dart';
import 'package:pezvo_operations/features/lookup/domain/lookup_models.dart';

Map<String, dynamic> _piece(
  String code, {
  bool done = false,
  bool manual = false,
  bool missing = false,
  bool lost = false,
}) => {
  'id': 'id-$code',
  'pieceCode': code,
  'label': 'Shirt',
  'colour': 'Blue',
  'done': done,
  'manual': manual,
  'missing': missing,
  'lost': lost,
};

Map<String, dynamic> _pieceModel([Map<String, dynamic> extra = const {}]) => {
  'id': 'p1',
  'pieceCode': 'G-AAA111',
  'orderId': 'o1',
  'orderNumber': 'PZV-20261220-0010',
  'serviceName': 'Wash + Iron',
  'tagStatus': 'Verified',
  ...extra,
};

void main() {
  group('CheckPiece / CheckList new fields', () {
    test('absent fields read as false / null (older server)', () {
      final p = CheckPiece.fromJson({
        'id': 'a',
        'pieceCode': 'G-1',
        'label': 'Shirt',
        'done': true,
      });
      expect(p.manual, isFalse);
      expect(p.missing, isFalse);
      expect(p.lost, isFalse);
      expect(p.photoUrl, isNull);
      expect(p.description, isNull);
      expect(p.statusText, isNull);
      final l = CheckList.fromJson({
        'tagged': true,
        'done': 1,
        'total': 1,
        'pieces': [_piece('G-1', done: true)],
      });
      expect(l.missing, 0);
      expect(l.note, isNull);
    });

    test('odd types do not crash', () {
      final p = CheckPiece.fromJson({
        'id': 7,
        'pieceCode': 'G-1',
        'manual': 'true',
        'missing': 1,
        'photoUrl': 42,
        'description': '   ',
      });
      expect(p.manual, isTrue);
      expect(p.missing, isFalse);
      expect(p.photoUrl, isNull);
      expect(p.description, isNull);
      final l = CheckList.fromJson({
        'tagged': true,
        'missing': '2',
        'note': 5,
        'pieces': 'nope',
      });
      expect(l.missing, 2);
      expect(l.note, isNull);
      expect(l.pieces, isEmpty);
    });

    test('status text: by hand / missing / lost', () {
      expect(
        CheckPiece.fromJson(_piece('G-1', done: true, manual: true)).statusText,
        '✓ by hand',
      );
      expect(
        CheckPiece.fromJson(_piece('G-1', missing: true)).statusText,
        'Missing',
      );
      // lost implies held back even if `missing` is false.
      final lost = CheckPiece.fromJson(_piece('G-1', lost: true));
      expect(lost.missing, isTrue);
      expect(lost.statusText, 'Lost');
      // A scanned (not manual) piece has no extra status.
      expect(CheckPiece.fromJson(_piece('G-1', done: true)).statusText, isNull);
    });

    test('held-back pieces leave the to-do list and never block', () {
      final l = CheckList.fromJson({
        'orderId': 'o1',
        'orderNumber': 'PZV-1',
        'tagged': true,
        'mode': 'required',
        'done': 2,
        'total': 2,
        'missing': 1,
        'note': '1 item held back (missing) — tell the customer we\'re looking for it.',
        'pieces': [
          _piece('G-1', done: true),
          _piece('G-2', done: true, manual: true),
          _piece('G-3', missing: true),
        ],
      });
      expect(l.todo, isEmpty);
      expect(l.heldBack.map((p) => p.pieceCode), ['G-3']);
      expect(l.scanned.length, 2);
      expect(l.allDone, isTrue);
      expect(canFinishCheck(l, packGate(l)), isTrue);
      expect(canFinishCheck(l, handoverGate(l)), isTrue);
    });

    test('without server counts, done / total skip held-back pieces', () {
      final l = CheckList.fromJson({
        'tagged': true,
        'pieces': [
          _piece('G-1', done: true),
          _piece('G-2'),
          _piece('G-3', missing: true),
        ],
      });
      expect(l.done, 1);
      expect(l.total, 2);
      expect(l.missing, 1);
      expect(l.todo.map((p) => p.pieceCode), ['G-2']);
    });

    test('withScan carries missing and note; total can drop to 0', () {
      final l = CheckList.fromJson({
        'tagged': true,
        'done': 0,
        'total': 1,
        'pieces': [_piece('G-1')],
      });
      final r = CheckScanResult.fromJson({
        'outcome': 'missing_marked',
        'message': '',
        'done': 0,
        'total': 0,
        'missing': 1,
        'note': 'held back',
        'pieces': [_piece('G-1', missing: true)],
      });
      final n = l.withScan(r);
      expect(n.total, 0);
      expect(n.missing, 1);
      expect(n.note, 'held back');
      expect(n.heldBack.length, 1);
      expect(n.allDone, isTrue);
    });
  });

  group('scan outcomes', () {
    const w = CheckWording.pack;
    CheckScanResult r(String outcome, [String message = '']) =>
        CheckScanResult(outcome: outcome, message: message);

    test('bag label is a neutral info, not an error', () {
      final n = w.noteFor(r('bag_label'));
      expect(n.tone, ScanTone.info);
      expect(n.message, contains('bag label'));
      expect(cueForOutcome('bag_label'), (tone: ScanTone.info, loud: false));
    });

    test('found = success, found in another order = warning', () {
      expect(w.noteFor(r('found', 'Found — packed')).tone, ScanTone.ok);
      final other = w.noteFor(
        r('found_other_order', 'Found — this belongs to PZV-2'),
      );
      expect(other.tone, ScanTone.info);
      expect(other.message, 'Found — this belongs to PZV-2');
      expect(cueForOutcome('found'), (tone: ScanTone.ok, loud: false));
      expect(cueForOutcome('found_other_order').tone, ScanTone.info);
      expect(cueForOutcome('wrong_order'), (tone: ScanTone.problem, loud: true));
      expect(cueForOutcome('???').tone, ScanTone.problem);
    });

    test('missing line: pack vs handover', () {
      expect(CheckWording.pack.missingLine(0), isNull);
      expect(
        CheckWording.pack.missingLine(1),
        "1 item missing — it won't block packing",
      );
      expect(
        CheckWording.pack.missingLine(2, note: 'ignored'),
        "2 items missing — it won't block packing",
      );
      expect(
        CheckWording.handover.missingLine(1, note: 'Server note'),
        'Server note',
      );
      expect(
        CheckWording.handover.missingLine(2),
        "2 items held back (missing) — tell the customer we're looking for it.",
      );
    });

    test('intake verify shows the server "Found —" / bag label message', () {
      final found = noteForVerify(
        VerifyResult(
          'wrong_order',
          'Found — this belongs to PZV-9, order status Ready.',
          null,
          null,
        ),
      );
      expect(found.message, 'Found — this belongs to PZV-9, order status Ready.');
      expect(found.tone, ScanTone.info);
      final bag = noteForVerify(
        const VerifyResult(
          'not_a_tag',
          "That's the bag label — scan the garment tags.",
          null,
          null,
        ),
      );
      expect(bag.tone, ScanTone.info);
    });
  });

  group('PieceModel / summary / found', () {
    test('new piece fields absent → defaults', () {
      final p = PieceModel.fromJson(_pieceModel());
      expect(p.isMissing, isFalse);
      expect(p.isLost, isFalse);
      expect(p.returnPending, isFalse);
      expect(p.packedManually, isFalse);
      expect(p.foundAt, isNull);
      expect(pieceModelFlag(p), isNull);
    });

    test('new piece fields present', () {
      final p = PieceModel.fromJson(
        _pieceModel({
          'isMissing': true,
          'missingReason': 'cant_find',
          'missingReasonLabel': "Can't find",
          'missingNote': 'Not on rail',
          'missingAt': '2026-12-20T07:00:00Z',
          'packedManually': true,
          'returnPending': 'true',
        }),
      );
      expect(p.isMissing, isTrue);
      expect(p.missingReasonLabel, "Can't find");
      expect(p.missingAt, isNotNull);
      expect(p.returnPending, isTrue);
      expect(pieceModelFlag(p), 'Missing');
    });

    test('summary counts tolerant', () {
      final s = GarmentSummary.fromJson({
        'active': 3,
        'missing': 1,
        'returnPending': '2',
      });
      expect(s.missing, 1);
      expect(s.returnPending, 2);
      expect(s.lost, 0);
      expect(s.packedManually, 0);
    });

    test('flag precedence', () {
      expect(pieceFlagText(isLost: true, isMissing: true), 'Lost');
      expect(pieceFlagText(returnPending: true), 'Found · return to customer');
      expect(pieceFlagText(foundAfterMissing: true), 'Found');
      expect(pieceFlagText(packedManually: true), 'Packed by hand');
      expect(pieceFlagText(), isNull);
    });

    test('texts', () {
      expect(itemsMissingText(0), isNull);
      expect(itemsMissingText(1), '1 item missing');
      expect(itemsMissingText(3), '3 items missing');
      expect(itemsToReturnText(1), '1 item to return');
      expect(itemsLostText(2), '2 items lost');
      expect(missingReasonLabel('customer_took'), 'Customer took it back');
      expect(missingReasonLabel('weird'), 'weird');
      expect(missingReasonLabel(null), 'Missing');
      expect(missingReasons.map((r) => r.code), [
        'cant_find',
        'damaged',
        'customer_took',
        'other',
      ]);
    });

    test('FoundResult: server message, fallbacks, bad piece', () {
      final r = FoundResult.fromJson({
        'piece': _pieceModel(),
        'orderId': 'o1',
        'orderNumber': 'PZV-1',
        'orderStatus': 'Ready for delivery',
        'delivered': false,
        'message': 'Found — this belongs to PZV-1, order status Ready.',
      });
      expect(r.piece?.id, 'p1');
      expect(r.message, startsWith('Found — this belongs to PZV-1'));
      final delivered = FoundResult.fromJson({'delivered': true});
      expect(delivered.message, contains('already delivered'));
      final bad = FoundResult.fromJson({
        'piece': {'id': 5},
        'orderNumber': 'PZV-2',
      });
      expect(bad.piece, isNull);
      expect(bad.message, 'Found — this belongs to PZV-2.');
    });
  });

  test('facility order list: missing / return counts tolerant', () {
    Map<String, dynamic> base(Map<String, dynamic> extra) => {
      'id': 'o1',
      'orderNumber': 'PZV-1',
      'status': 'Processing',
      ...extra,
    };
    final old = FacilityOrderModel.fromJson(base({}));
    expect(old.missingItems, 0);
    expect(old.returnItems, 0);
    final now = FacilityOrderModel.fromJson(
      base({'missingItems': 1, 'returnItems': '2'}),
    );
    expect(now.missingItems, 1);
    expect(now.returnItems, 2);
  });

  group('lookup', () {
    test('order counts, piece flags, recovered banner', () {
      final r = LookupResult.fromJson({
        'outcome': 'found',
        'recovered': true,
        'recoveredMessage': 'Found — this belongs to PZV-1, order status Ready.',
        'order': {
          'id': 'o1',
          'orderNumber': 'PZV-1',
          'missingCount': 1,
          'returnCount': 1,
        },
        'pieces': [
          {'id': 'a', 'pieceCode': 'G-1', 'isMissing': true},
          {'id': 'b', 'pieceCode': 'G-2', 'returnPending': true},
          {'id': 'c', 'pieceCode': 'G-3', 'isLost': true, 'packedManually': 1},
        ],
      });
      expect(r.recoveredText, startsWith('Found —'));
      expect(r.recoveredNeedsReturn, isFalse);
      expect(r.orderFlags, [
        '1 item missing',
        '1 item lost',
        '1 item to return',
      ]);
      expect(r.pieces[0].problemFlag, 'Missing');
      expect(r.pieces[0].canMarkFound, isTrue);
      expect(r.pieces[2].problemFlag, 'Lost');
      expect(r.pieces[2].canMarkFound, isFalse);
      expect(r.pieces[2].packedManually, isFalse);
    });

    test('older server: no flags, no banner', () {
      final r = LookupResult.fromJson({
        'outcome': 'found',
        'order': {'id': 'o1', 'orderNumber': 'PZV-1'},
        'pieces': [
          {'id': 'a', 'pieceCode': 'G-1'},
        ],
      });
      expect(r.recovered, isFalse);
      expect(r.recoveredText, isNull);
      expect(r.orderFlags, isEmpty);
      expect(r.order!.missingCount, 0);
      expect(r.pieces.single.problemFlag, isNull);
    });

    test('recovered after delivery → return banner', () {
      final r = LookupResult.fromJson({
        'outcome': 'found',
        'recovered': true,
        'recoveredMessage':
            'Found — order PZV-1 was already delivered. Keep it aside for a return trip.',
        'order': {'id': 'o1', 'orderNumber': 'PZV-1'},
      });
      expect(r.recoveredNeedsReturn, isTrue);
    });
  });

  group('check screen: never stuck', () {
    Future<void> pump(
      WidgetTester t, {
      required Map<String, dynamic> list,
      required CheckWording wording,
      required CheckGate Function(CheckList) gate,
      Future<CheckScanResult> Function(CheckPiece, String)? byHand,
      Future<CheckScanResult?> Function(CheckPiece, MissingReport)? missing,
    }) async {
      await t.pumpWidget(
        ProviderScope(
          overrides: [onlineProvider.overrideWith((ref) => Stream.value(true))],
          child: MaterialApp(
            theme: AppTheme.light,
            home: GarmentCheckScreen(
              wording: wording,
              load: () async => CheckList.fromJson(list),
              scan: (c) async =>
                  const CheckScanResult(outcome: 'invalid', message: ''),
              gateOf: gate,
              finishLabel: 'All done — Continue',
              onFinish: () async {},
              confirmByHand: byHand,
              reportMissing: missing,
              scannerBuilder: (onCode) =>
                  TextField(key: const Key('code'), onSubmitted: onCode),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
    }

    testWidgets('handover with a held-back item: note shown, continue on', (
      t,
    ) async {
      await pump(
        t,
        wording: CheckWording.handover,
        gate: handoverGate,
        list: {
          'orderId': 'o1',
          'orderNumber': 'PZV-1',
          'tagged': true,
          'mode': 'required',
          'done': 1,
          'total': 1,
          'missing': 1,
          'note':
              "1 item held back (missing) — tell the customer we're looking for it.",
          'pieces': [
            _piece('G-1', done: true),
            _piece('G-2', missing: true),
          ],
        },
      );
      expect(
        find.text(
          "1 item held back (missing) — tell the customer we're looking for it.",
        ),
        findsOneWidget,
      );
      expect(find.text('Missing'), findsOneWidget);
      final btn = t.widget<ElevatedButton>(
        find.ancestor(
          of: find.text('All done — Continue'),
          matching: find.byWidgetPredicate((w) => w is ElevatedButton),
        ),
      );
      expect(btn.onPressed, isNotNull);
    });

    testWidgets('tap a row → Confirm by hand → reason → row shows by hand', (
      t,
    ) async {
      String? gotReason;
      await pump(
        t,
        wording: CheckWording.pack,
        gate: packGate,
        list: {
          'orderId': 'o1',
          'orderNumber': 'PZV-1',
          'tagged': true,
          'done': 0,
          'total': 1,
          'pieces': [_piece('G-1')],
        },
        byHand: (p, reason) async {
          gotReason = reason;
          return CheckScanResult.fromJson({
            'outcome': 'manual_ok',
            'message': '',
            'done': 1,
            'total': 1,
            'pieces': [_piece('G-1', done: true, manual: true)],
          });
        },
      );
      expect(find.text('Tag won’t scan or garment not here? Tap it.'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('check-row-G-1')));
      await t.pumpAndSettle();
      // No reprint offered (no callback), but by hand is.
      expect(find.byKey(const ValueKey('check-action-reprint')), findsNothing);
      expect(find.byKey(const ValueKey('check-action-missing')), findsNothing);
      await t.tap(find.byKey(const ValueKey('check-action-byHand')));
      await t.pumpAndSettle();
      await t.tap(find.text('Tag unreadable'));
      await t.pump();
      await t.tap(find.text('Continue'));
      await t.pumpAndSettle();
      expect(gotReason, 'Tag unreadable');
      expect(find.text('✓ by hand'), findsOneWidget);
      expect(find.text('1 of 1 packed'), findsOneWidget);
    });

    testWidgets('Item missing → reason → row drops out, red line shown', (
      t,
    ) async {
      MissingReport? got;
      await pump(
        t,
        wording: CheckWording.pack,
        gate: packGate,
        list: {
          'orderId': 'o1',
          'orderNumber': 'PZV-1',
          'tagged': true,
          'done': 1,
          'total': 2,
          'pieces': [_piece('G-1', done: true), _piece('G-2')],
        },
        missing: (p, r) async {
          got = r;
          return CheckScanResult.fromJson({
            'outcome': 'missing_marked',
            'message': '',
            'done': 1,
            'total': 1,
            'missing': 1,
            'pieces': [_piece('G-1', done: true), _piece('G-2', missing: true)],
          });
        },
      );
      await t.tap(find.byKey(const ValueKey('check-row-G-2')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('check-action-missing')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('missing-reason-cant_find')));
      await t.pump();
      await t.tap(find.text('Mark missing'));
      await t.pumpAndSettle();
      expect(got?.reasonCode, 'cant_find');
      expect(got?.photoPath, isNull);
      expect(find.text("1 item missing — it won't block packing"), findsOneWidget);
      expect(find.text('1 of 1 packed'), findsOneWidget);
      expect(find.text('All done — Continue'), findsOneWidget);
    });
  });
}
