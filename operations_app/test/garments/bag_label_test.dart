import 'package:flutter_test/flutter_test.dart';
import 'package:pezvo_operations/features/garments/printing/bag_label.dart';
import 'package:pezvo_operations/features/garments/printing/bag_label_data.dart';
import 'package:pezvo_operations/features/garments/printing/tag_label.dart';

const _payload = 'pezvo:v1:order:0123456789abcdef0123456789abcdef';

BagLabelData _bag([Map<String, dynamic> extra = const {}]) =>
    BagLabelData.fromJson({
      'orderId': 'o1',
      'orderNumber': 'PZV-20261220-0010',
      'payload': _payload,
      'customerFirstName': 'Ravi',
      'garmentCount': 5,
      'careKind': 'premium',
      'careLabel': 'PREMIUM',
      'isExpressDelivery': false,
      'pickupDate': '2026-12-20',
      'pickupDateLabel': '20 Dec',
      ...extra,
    });

void main() {
  group('BagLabelData', () {
    test('parses the contract', () {
      final b = _bag();
      expect(b.payload, _payload);
      expect(b.bigNumber, '0010');
      expect(b.garmentsText, '5 garments');
      expect(b.careLabel, 'PREMIUM');
      expect(b.isExpressMark, isFalse);
      expect(b.pickupText, 'Picked 20 Dec');
    });

    test('tolerant: missing / odd fields', () {
      final b = BagLabelData.fromJson({
        'orderNumber': 'PZV-1',
        'garmentCount': '1',
        'careKind': 'express',
        'pickupDate': '2026-03-05',
        'customerFirstName': '  ',
      });
      expect(b.payload, 'PZV-1'); // order number still finds the order
      expect(b.garmentsText, '1 garment');
      expect(b.careLabel, 'EXPRESS');
      expect(b.isExpressMark, isTrue);
      expect(b.pickupDateLabel, '5 Mar');
      expect(b.customerFirstName, isNull);
      final empty = BagLabelData.fromJson(const {});
      expect(empty.garmentsText, isNull);
      expect(empty.pickupText, isNull);
      expect(empty.careLabel, isNull);
    });

    test('express delivery without a care label prints EXPRESS', () {
      final b = BagLabelData.fromJson({
        'orderNumber': 'PZV-2',
        'careKind': 'regular',
        'isExpressDelivery': true,
      });
      expect(b.careLabel, 'EXPRESS');
    });
  });

  group('TSPL bag label', () {
    test('QR of the payload, big number, details, one PRINT', () {
      final b = TsplBagLabelBuilder(widthMm: 50, heightMm: 25);
      final cmds = b.label(_bag());
      expect(cmds, contains('QRCODE 12,12,M,'));
      expect(cmds, contains('"$_payload"'));
      expect(cmds, contains('"0010"'));
      expect(cmds, contains('Ravi'));
      expect(cmds, contains('5 garments'));
      expect(cmds, contains('PREMIUM'));
      // Short label: the date sits beside PREMIUM without "Picked".
      expect(cmds, contains('"20 Dec"'));
      expect(cmds, contains('"#20261220-0010"'));
      expect(cmds, isNot(contains('REVERSE')));
      expect('PRINT 1,1'.allMatches(cmds).length, 1);
      expect(cmds.startsWith('CLS'), isTrue);
    });

    test('everything stays on the label', () {
      for (final spec in LabelSpec.presets) {
        final b = TsplBagLabelBuilder(
          widthMm: spec.widthMm,
          heightMm: spec.heightMm,
        );
        for (final line in b.label(_bag()).split('\r\n')) {
          final m = RegExp(r'^TEXT (\d+),(\d+),"(\d)"').firstMatch(line);
          if (m == null) continue;
          final y = int.parse(m.group(2)!);
          expect(y + 20, lessThanOrEqualTo(b.base.heightDots), reason: line);
          expect(
            int.parse(m.group(1)!),
            lessThan(b.base.widthDots),
            reason: line,
          );
        }
      }
    });

    test('regular order: full "Picked" date on its own line', () {
      final b = TsplBagLabelBuilder(widthMm: 50, heightMm: 25);
      final cmds = b.label(_bag({'careKind': 'regular', 'careLabel': null}));
      expect(cmds, contains('"Picked 20 Dec"'));
      expect(cmds, isNot(contains('PREMIUM')));
    });

    test('EXPRESS inverted; quotes escaped; job has header', () {
      final b = TsplBagLabelBuilder(widthMm: 50, heightMm: 30);
      final cmds = b.job(
        _bag({'careLabel': 'EXPRESS', 'customerFirstName': 'A"B'}),
      );
      expect(cmds, startsWith('SIZE 50 mm,30 mm'));
      expect(cmds, contains('REVERSE'));
      expect(cmds, contains(r'A\["]B'));
    });

    test('QR cell size scales and is clamped', () {
      expect(TsplBagLabelBuilder.qrCell(176), 6);
      expect(TsplBagLabelBuilder.qrCell(10), 2);
      expect(TsplBagLabelBuilder.qrCell(1000), 8);
    });
  });

  test('PDF bag label builds one page', () async {
    final bytes = await buildBagLabelPdf(_bag(), LabelSpec.fallback);
    expect(bytes.length, greaterThan(500));
    final text = String.fromCharCodes(bytes);
    expect(RegExp(r'/Type\s*/Page[^s]').allMatches(text).length, 1);
  });
}
