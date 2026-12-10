import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:pezvo_operations/features/garments/printing/bluetooth_transport.dart';
import 'package:pezvo_operations/features/garments/printing/tag_label.dart';
import 'package:pezvo_operations/features/garments/printing/tag_label_data.dart';
import 'package:pezvo_operations/features/garments/printing/tag_printer.dart';
import 'package:pezvo_operations/features/garments/printing/tspl.dart';

final _tag = TagLabelData(
  pieceCode: 'G-7KQ2MX',
  payload: 'pezvo:v1:piece:0000',
  orderNumber: 'PZV-20261208-0001',
  itemName: 'Shirt, Blue - W+I',
  customerFirstName: 'Ravi',
  dueAt: DateTime(2026, 12, 12, 18),
);

List<String> _lines(String s) => s.split('\r\n')..removeLast();

/// Every TEXT/BARCODE command must stay inside the label.
void _expectInside(String label, TsplLabelBuilder b) {
  final re = RegExp(r'^(TEXT|BARCODE) (\d+),(\d+),');
  for (final l in _lines(label)) {
    final m = re.firstMatch(l);
    if (m == null) continue;
    final x = int.parse(m[2]!), y = int.parse(m[3]!);
    expect(x, inInclusiveRange(0, b.widthDots - 1), reason: l);
    expect(y, inInclusiveRange(0, b.heightDots - 1), reason: l);
  }
}

void main() {
  group('TSPL builder', () {
    test('header sets size, gap and direction once per job', () {
      const b = TsplLabelBuilder(widthMm: 50, heightMm: 25);
      final job = b.job([_tag, _tag]);
      expect(job, startsWith('SIZE 50 mm,25 mm\r\nGAP 2 mm,0 mm\r\n'));
      expect('SIZE'.allMatches(job).length, 1);
      expect(RegExp(r'^CLS$', multiLine: true).allMatches(job).length, 2);
      expect(RegExp(r'^PRINT 1,1$', multiLine: true).allMatches(job).length, 2);
      expect(job.endsWith('\r\n'), isTrue);
    });

    test(
      '50 x 25 mm: big code, Code128 of the code, order, item, name, due',
      () {
        const b = TsplLabelBuilder(widthMm: 50, heightMm: 25);
        final l = b.label(_tag);
        expect(l, contains('"5",0,1,1,"G-7KQ2MX"'));
        expect(
          l,
          contains(RegExp(r'BARCODE \d+,\d+,"128",\d+,0,0,2,2,"G-7KQ2MX"')),
        );
        expect(l, contains('"#PZV-20261208-0001"'));
        expect(l, contains('"Shirt, Blue - W+I"'));
        expect(l, contains('"Ravi"'));
        // Tight beside a 6-char code: the date drops the "Due" word, never cut.
        expect(l, contains('"12 Dec"'));
        _expectInside(l, b);
      },
    );

    test('40 x 30 mm: name and due date move to their own line', () {
      const b = TsplLabelBuilder(widthMm: 40, heightMm: 30);
      final l = b.label(_tag);
      expect(l, contains('"Ravi  Due 12 Dec"'));
      _expectInside(l, b);
      // Barcode fits between the margins.
      final m = RegExp(
        r'BARCODE (\d+),\d+,"128",\d+,0,0,(\d+),',
      ).firstMatch(l)!;
      final x = int.parse(m[1]!), narrow = int.parse(m[2]!);
      expect(
        x + TsplLabelBuilder.code128Modules('G-7KQ2MX') * narrow,
        lessThanOrEqualTo(b.widthDots),
      );
    });

    test('5-char code leaves room for "Due 12 Dec" beside it', () {
      const b = TsplLabelBuilder(widthMm: 50, heightMm: 25);
      final l = b.label(
        TagLabelData(
          pieceCode: 'G-7KQ2M',
          payload: '',
          orderNumber: 'X',
          itemName: 'Shirt',
          customerFirstName: 'Ravi',
          dueAt: DateTime(2026, 12, 12),
        ),
      );
      expect(l, contains('"Due 12 Dec"'));
      _expectInside(l, b);
    });

    test('old 5-char codes print too', () {
      const b = TsplLabelBuilder(widthMm: 50, heightMm: 25);
      final l = b.label(
        TagLabelData(
          pieceCode: 'G-7KQ2M',
          payload: '',
          orderNumber: 'X',
          itemName: '',
        ),
      );
      expect(l, contains('"128"'));
      expect(l, contains('"G-7KQ2M"'));
      expect(l, contains('"Garment"')); // empty item name fallback
      expect(l, isNot(contains('Due')));
    });

    test('quotes are escaped, non-ASCII stripped, long text clipped', () {
      const b = TsplLabelBuilder(widthMm: 40, heightMm: 30);
      final l = b.label(
        TagLabelData(
          pieceCode: 'G-ABCDE',
          payload: '',
          orderNumber: 'PZV-1',
          itemName: 'Kurta "silk" – très long description that never ends',
          customerFirstName: 'Zoë',
        ),
      );
      expect(l, contains(r'Kurta \["]silk\["] - trs long'));
      expect(l, contains('"Zo"'));
      final textLines = _lines(l).where((x) => x.startsWith('TEXT'));
      for (final t in textLines) {
        final content = t.substring(t.indexOf(',"', t.indexOf('0,1,1')) + 2);
        // 40 mm label, font 2 (12 dots): at most 24 chars + escapes.
        expect(content.replaceAll(r'\["]', '"').length, lessThanOrEqualTo(25));
      }
      expect(() => ascii.encode(l), returnsNormally);
    });

    test('Code128 module width shrinks for long data, never below 1', () {
      expect(TsplLabelBuilder.code128Narrow('G-7KQ2M', 376), 2);
      expect(TsplLabelBuilder.code128Narrow('G-7KQ2M', 500), 3);
      expect(TsplLabelBuilder.code128Narrow('X' * 60, 300), 1);
    });

    test('test label is a complete job', () {
      const b = TsplLabelBuilder(widthMm: 50, heightMm: 25);
      final t = b.testLabel();
      expect(t, startsWith('SIZE 50 mm,25 mm'));
      expect(t, contains('G-TEST1'));
      expect(t.trimRight(), endsWith('PRINT 1,1'));
    });
  });

  group('Bluetooth TSPL printer', () {
    test('connects, sends header + one write per tag', () async {
      final t = _FakeTransport();
      final p = BluetoothTsplPrinter(
        address: 'AA:BB',
        printerName: 'Label printer',
        transport: t,
      );
      final r = await p.printTags(
        [_tag, _tag, _tag],
        const LabelSpec(50, 25),
        jobName: 'x',
      );
      expect(r.submitted, isTrue);
      expect(t.connectedTo, 'AA:BB');
      expect(t.writes.length, 4);
      expect(utf8.decode(t.writes.first), startsWith('SIZE 50 mm,25 mm'));
    });

    test('a dropped connection says how many tags went out', () async {
      final t = _FakeTransport(failOnWrite: 3);
      final p = BluetoothTsplPrinter(
        address: 'AA:BB',
        printerName: 'P',
        transport: t,
      );
      final r = await p.printTags(
        [_tag, _tag, _tag],
        const LabelSpec(50, 25),
        jobName: 'x',
      );
      expect(r.submitted, isFalse);
      expect(r.error, 'Connection dropped after 2 of 3 tags');
    });

    test('cannot connect → plain message, nothing written', () async {
      final t = _FakeTransport(canConnect: false);
      final r = await BluetoothTsplPrinter(
        address: 'AA:BB',
        printerName: 'Shop printer',
        transport: t,
      ).printTags([_tag], const LabelSpec(50, 25), jobName: 'x');
      expect(r.submitted, isFalse);
      expect(r.error, contains('Could not connect to Shop printer'));
      expect(t.writes, isEmpty);
    });

    test('Bluetooth off is reported, not thrown', () async {
      final t = _FakeTransport(problem: 'Bluetooth is off.');
      final r = await BluetoothTsplPrinter(
        address: 'AA:BB',
        printerName: 'P',
        transport: t,
      ).printTest(const LabelSpec(40, 30));
      expect(r.submitted, isFalse);
      expect(r.error, 'Bluetooth is off.');
    });
  });
}

class _FakeTransport implements RawPrinterTransport {
  final bool canConnect;
  final int? failOnWrite; // 0-based index of the write that fails
  final String? problem;
  _FakeTransport({this.canConnect = true, this.failOnWrite, this.problem});

  String? connectedTo;
  final writes = <List<int>>[];

  @override
  Future<bool> connect(String address) async {
    if (problem != null) throw BluetoothProblem(problem!);
    if (!canConnect) return false;
    connectedTo = address;
    return true;
  }

  @override
  Future<bool> isConnected() async => connectedTo != null;

  @override
  Future<bool> write(List<int> bytes) async {
    if (failOnWrite == writes.length) return false;
    writes.add(bytes);
    return true;
  }

  @override
  Future<void> disconnect() async => connectedTo = null;

  @override
  Future<List<PairedPrinter>> pairedPrinters() async => const [];
}
