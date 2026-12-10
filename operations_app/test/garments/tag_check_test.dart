import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pezvo_operations/features/garments/data/garment_repository.dart';
import 'package:pezvo_operations/features/garments/domain/garment_models.dart';
import 'package:pezvo_operations/features/garments/domain/tag_check.dart';
import 'package:pezvo_operations/features/garments/printing/tag_label.dart';
import 'package:pezvo_operations/features/garments/printing/tag_label_data.dart';
import 'package:pezvo_operations/features/garments/printing/tag_print_service.dart';
import 'package:pezvo_operations/features/garments/printing/tag_printer.dart';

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
  group('ScanDebouncer', () {
    final t0 = DateTime(2026, 12, 10, 10);

    test('same code inside the window is ignored, case/space-insensitive', () {
      final d = ScanDebouncer(window: const Duration(seconds: 3));
      expect(d.accept('G-7KQ2M', t0), isTrue);
      expect(
        d.accept(' g-7kq2m ', t0.add(const Duration(seconds: 1))),
        isFalse,
      );
      expect(d.accept('G-7KQ2M', t0.add(const Duration(seconds: 4))), isTrue);
    });

    test('a different code is accepted immediately', () {
      final d = ScanDebouncer();
      expect(d.accept('G-AAAAA', t0), isTrue);
      expect(d.accept('G-BBBBB', t0), isTrue);
      expect(d.accept('G-AAAAA', t0), isTrue); // A again after B
    });

    test('touch restarts the window after slow handling; reset forgets', () {
      final d = ScanDebouncer(window: const Duration(seconds: 3));
      d.accept('G-AAAAA', t0);
      d.touch(t0.add(const Duration(seconds: 5))); // network was slow
      expect(d.accept('G-AAAAA', t0.add(const Duration(seconds: 6))), isFalse);
      d.reset();
      expect(d.accept('G-AAAAA', t0.add(const Duration(seconds: 6))), isTrue);
      expect(d.accept('   ', t0), isFalse);
    });
  });

  group('KeyboardWedgeBuffer (handheld scanner)', () {
    final t0 = DateTime(2026, 12, 10, 10);
    Duration ms(int n) => Duration(milliseconds: n);

    test('fast characters then Enter make one code', () {
      final b = KeyboardWedgeBuffer();
      var t = t0;
      for (final c in 'G-7KQ2MX'.split('')) {
        b.addChar(c, t = t.add(ms(8)));
      }
      expect(b.enter(t.add(ms(8))), 'G-7KQ2MX');
      expect(b.isEmpty, isTrue);
    });

    test('a pause starts a new code; short or stale input is dropped', () {
      final b = KeyboardWedgeBuffer();
      b.addChar('x', t0);
      b.addChar('G', t0.add(ms(900))); // stray key long before
      b.addChar('-', t0.add(ms(910)));
      b.addChar('A', t0.add(ms(920)));
      b.addChar('B', t0.add(ms(930)));
      expect(b.enter(t0.add(ms(940))), 'G-AB');
      b.addChar('A', t0.add(ms(1000)));
      expect(b.enter(t0.add(ms(1010))), isNull); // too short
      b.addChar('G', t0.add(ms(2000)));
      b.addChar('-', t0.add(ms(2010)));
      b.addChar('A', t0.add(ms(2020)));
      b.addChar('B', t0.add(ms(2030)));
      expect(b.enter(t0.add(ms(3000))), isNull); // Enter long after: stale
    });

    test('control characters are ignored', () {
      final b = KeyboardWedgeBuffer();
      for (final c in ['G', '\t', '-', 'A', 'B', 'C']) {
        b.addChar(c, t0);
      }
      expect(b.enter(t0), 'G-ABC');
    });
  });

  group('progress and matching', () {
    test('"9 / 13 checked" style label, remaining list and tag summary', () {
      final o = _order([
        _p('G-AAAAA', verified: true),
        _p('G-BBBBB'),
        _p('G-CCCCC'),
        _p('G-DDDDD', verified: true, parent: 'id-G-AAAAA'),
      ]);
      final p = TagCheckProgress.of(o);
      expect(p.label, '2 / 4 checked');
      expect(p.remaining.map((x) => x.pieceCode), ['G-BBBBB', 'G-CCCCC']);
      expect(p.allChecked, isFalse);
      expect(p.fraction, .5);
      expect(p.summaryLine, 'Tags 3/3 · Checked 2/4');
    });

    test('empty order is never "all checked"', () {
      final p = TagCheckProgress.of(_order([]));
      expect(p.allChecked, isFalse);
      expect(p.label, '0 / 0 checked');
      expect(TagCheckProgress.of(null).total, 0);
    });

    test('matchPiece: code, code without dash, lower case, payload', () {
      final pieces = _order([_p('G-7KQ2M'), _p('G-ZZZZZZ')]).pieces;
      expect(matchPiece(pieces, 'g-7kq2m')?.pieceCode, 'G-7KQ2M');
      expect(matchPiece(pieces, 'G7KQ2M')?.pieceCode, 'G-7KQ2M');
      expect(matchPiece(pieces, pieces[1].payload)?.pieceCode, 'G-ZZZZZZ');
      expect(matchPiece(pieces, 'G-NOPE2'), isNull);
    });

    test('a second scan of a checked tag is answered locally', () {
      final o = _order([_p('G-AAAAA', verified: true), _p('G-BBBBB')]);
      final n = localDuplicateNote(o, 'g-aaaaa');
      expect(n?.tone, ScanTone.info);
      expect(n?.message, 'Already checked: G-AAAAA · Shirt');
      expect(localDuplicateNote(o, 'G-BBBBB'), isNull); // not yet checked
      expect(localDuplicateNote(o, 'G-OTHER'), isNull); // server decides
    });

    test('verify outcomes become one short inline message', () {
      VerifyResult r(String outcome, [String msg = '']) =>
          VerifyResult(outcome, msg, PieceModel.fromJson(_p('G-AAAAA')), null);
      expect(noteForVerify(r('verified')).tone, ScanTone.ok);
      expect(noteForVerify(r('verified')).message, 'Checked G-AAAAA · Shirt');
      expect(noteForVerify(r('already')).tone, ScanTone.info);
      final wrong = noteForVerify(
        r('wrong_order', 'Wrong order: tag G-AAAAA belongs to #PZV-9.'),
      );
      expect(wrong.tone, ScanTone.problem);
      expect(wrong.message, contains('Put this garment aside'));
      expect(
        noteForVerify(const VerifyResult('not_found', '', null, null)).message,
        'That code is not a Pezvo tag.',
      );
    });
  });

  group('print service', () {
    test('records one submitted print with the printer id', () async {
      final repo = _PrintRepo();
      final r = await TagPrintService(repo).printPieces(
        [PieceModel.fromJson(_p('G-AAAAA'))],
        printer: _OkPrinter(),
        spec: LabelSpec.fallback,
        context: const TagLabelContext(customerFirstName: 'Ravi'),
      );
      expect(r.printed, isTrue);
      expect(r.saved, isTrue);
      expect(repo.calls, 1);
      expect(repo.lastAdapter, 'fake');
      expect(repo.lastSubmitted, isTrue);
    });

    test('server save retried with the same key; tags still usable', () async {
      final repo = _PrintRepo(failTimes: 5);
      final r = await TagPrintService(repo).printPieces(
        [PieceModel.fromJson(_p('G-AAAAA'))],
        printer: _OkPrinter(),
        spec: LabelSpec.fallback,
      );
      expect(r.printed, isTrue);
      expect(r.saved, isFalse);
      expect(repo.calls, 3);
      expect(repo.keys.toSet().length, 1);
      expect(r.message, contains('scan them anyway'));
    });

    test('reprint needs a reason', () {
      expect(
        TagPrintService.needsReprintReason([
          PieceModel.fromJson(_p('G-A', printCount: 1)),
        ]),
        isTrue,
      );
      expect(
        TagPrintService.needsReprintReason([PieceModel.fromJson(_p('G-A'))]),
        isFalse,
      );
    });
  });
}

class _PrintRepo extends GarmentRepository {
  final int failTimes;
  int calls = 0;
  final keys = <String>[];
  String? lastAdapter;
  bool? lastSubmitted;
  _PrintRepo({this.failTimes = 0}) : super(Dio());

  @override
  Future<List<PieceModel>> recordPrint({
    required List<String> pieceIds,
    required bool submitted,
    required String adapter,
    required String idempotencyKey,
    String? reason,
    String? error,
  }) async {
    calls++;
    keys.add(idempotencyKey);
    lastAdapter = adapter;
    lastSubmitted = submitted;
    if (calls <= failTimes) throw Exception('network');
    return const [];
  }
}

class _OkPrinter implements TagPrinter {
  @override
  String get adapterId => 'fake';
  @override
  String get name => 'Fake';
  @override
  bool get validatedForProduction => false;
  @override
  Future<PrintAttempt> printTags(
    List<TagLabelData> tags,
    LabelSpec spec, {
    required String jobName,
  }) async {
    expect(tags.single.customerFirstName, anyOf(isNull, 'Ravi'));
    return const PrintAttempt.submitted();
  }
}
