import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:pezvo_operations/features/garments/printing/bag_label_data.dart';
import 'package:pezvo_operations/features/garments/printing/tag_label.dart';
import 'package:pezvo_operations/features/garments/printing/tspl.dart';

// Order bag label, on the same label stock and printers as the garment tags:
//
//   [QR]  0010                 (big: end of the order number)
//         #PZV-20261220-0010
//         Ravi
//         5 garments
//         EXPRESS  Picked 20 Dec
//
// The QR holds only `pezvo:v1:order:<id>`: scanning it anywhere (lookup,
// pack check) finds the order and every garment in it.

String _plain(String s) => TsplLabelBuilder.sanitize(s);

/// One-page PDF of the bag label (phone print dialog / share).
Future<Uint8List> buildBagLabelPdf(BagLabelData b, LabelSpec spec) async {
  final doc = pw.Document(title: 'Pezvo bag label', author: 'Pezvo');
  final f = spec.format;
  final qr = f.availableHeight.clamp(0, f.availableWidth * .45).toDouble();
  final scale = (spec.heightMm / 25).clamp(.8, 1.4);
  final lines = [
    if (b.customerFirstName != null) _plain(b.customerFirstName!),
    ?b.garmentsText,
  ];
  doc.addPage(
    pw.Page(
      pageFormat: f,
      build: (_) => pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.center,
        children: [
          pw.BarcodeWidget(
            barcode: pw.Barcode.qrCode(
              errorCorrectLevel: pw.BarcodeQRCorrectionLevel.medium,
            ),
            data: b.payload,
            width: qr,
            height: qr,
            drawText: false,
          ),
          pw.SizedBox(width: 2 * PdfPageFormat.mm),
          pw.Expanded(
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              mainAxisAlignment: pw.MainAxisAlignment.spaceEvenly,
              children: [
                pw.FittedBox(
                  child: pw.Text(
                    _plain(b.bigNumber),
                    style: pw.TextStyle(
                      fontSize: 20 * scale,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                ),
                pw.Text(
                  '#${_plain(b.orderNumber)}',
                  maxLines: 1,
                  style: pw.TextStyle(fontSize: 6 * scale),
                ),
                for (final l in lines)
                  pw.Text(
                    l,
                    maxLines: 1,
                    style: pw.TextStyle(
                      fontSize: 7 * scale,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                _careLine(b, scale),
              ],
            ),
          ),
        ],
      ),
    ),
  );
  return doc.save();
}

pw.Widget _careLine(BagLabelData b, double scale) {
  final care = b.careLabel;
  final date = b.pickupText;
  if (care == null && date == null) return pw.SizedBox();
  final express = b.isExpressMark;
  return pw.Row(
    children: [
      if (care != null)
        pw.Container(
          padding: const pw.EdgeInsets.symmetric(horizontal: 1.2),
          color: express ? PdfColors.black : null,
          child: pw.Text(
            care,
            style: pw.TextStyle(
              fontSize: 6.5 * scale,
              fontWeight: pw.FontWeight.bold,
              color: express ? PdfColors.white : PdfColors.black,
            ),
          ),
        ),
      if (care != null && date != null) pw.SizedBox(width: 1.5 * PdfPageFormat.mm),
      if (date != null)
        pw.Text(_plain(date), style: pw.TextStyle(fontSize: 6 * scale)),
    ],
  );
}

/// TSPL commands for one bag label (203 dpi). Pure: unit-tested.
class TsplBagLabelBuilder {
  final TsplLabelBuilder base;
  TsplBagLabelBuilder({required double widthMm, required double heightMm})
    : base = TsplLabelBuilder(widthMm: widthMm, heightMm: heightMm);

  static const _font2 = (12, 20);

  String _q(String s) => s.replaceAll('"', r'\["]');
  String _text(int x, int y, String font, String s) =>
      'TEXT $x,$y,"$font",0,1,1,"${_q(s)}"';
  static String _clip(String s, int max) =>
      max <= 0 ? '' : (s.length <= max ? s : s.substring(0, max));

  /// QR cell size (dots) so the code fills about [room] dots.
  /// A version-3 QR (enough for `pezvo:v1:order:<32 hex>`) is 29 modules.
  static int qrCell(int room) => (room ~/ 29).clamp(2, 8);

  String label(BagLabelData b) {
    final w = base.widthDots, h = base.heightDots;
    final m = (1.5 * base.dotsPerMm).round();
    final out = <String>['CLS'];

    // QR on the left, as tall as the label allows (at most ~45% of width).
    final qrRoom = (h - 2 * m).clamp(0, (w * .45).round());
    final cell = qrCell(qrRoom);
    out.add('QRCODE $m,$m,M,$cell,A,0,"${_q(b.payload)}"');

    final x = m + 29 * cell + base.dotsPerMm * 2;
    final room = w - m - x;
    final chars = room ~/ _font2.$1;
    var y = m;

    // Big number: the largest built-in font that fits.
    final big = TsplLabelBuilder.sanitize(b.bigNumber);
    final bigFont = big.length * 32 <= room
        ? '5'
        : (big.length * 24 <= room ? '4' : '3');
    out.add(_text(x, y, bigFont, big));
    y += switch (bigFont) {
          '5' => 48,
          '4' => 32,
          _ => 24,
        } +
        4;

    final number = '#${TsplLabelBuilder.sanitize(b.orderNumber)}';
    out.add(
      _text(
        x,
        y,
        '2',
        number.length <= chars || chars <= 1
            ? _clip(number, chars)
            : '#${number.substring(number.length - (chars - 1)).replaceFirst(RegExp('^-+'), '')}',
      ),
    );
    y += 24;
    final name = b.customerFirstName == null
        ? null
        : TsplLabelBuilder.sanitize(b.customerFirstName!);
    for (final l in [
      if (name != null && name.isNotEmpty) name,
      ?b.garmentsText,
    ]) {
      out.add(_text(x, y, '2', _clip(l, chars)));
      y += 24;
    }
    final care = b.careLabel == null
        ? null
        : TsplLabelBuilder.sanitize(b.careLabel!);
    final long = b.pickupText, short = b.pickupDateLabel;
    if (care != null && care.isNotEmpty) {
      final cw = care.length * _font2.$1;
      out.add(_text(x, y, '2', care));
      if (b.isExpressMark) out.add('REVERSE ${x - 2},${y - 1},${cw + 4},22');
      // "Picked 20 Dec" beside the mark if it fits, else just "20 Dec",
      // else on the next line when there is room.
      final left = chars - care.length - 1;
      final date = long != null && long.length <= left
          ? long
          : (short != null && short.length <= left ? short : null);
      if (date != null) {
        out.add(_text(x + cw + _font2.$1, y, '2', date));
      } else if (long != null && y + 24 + _font2.$2 <= h - m) {
        out.add(_text(x, y + 24, '2', _clip(long, chars)));
      }
    } else if (long != null) {
      out.add(_text(x, y, '2', _clip(long, chars)));
    }
    out.add('PRINT 1,1');
    return out.map((l) => '$l\r\n').join();
  }

  /// Header + label, ready to send.
  String job(BagLabelData b) => base.header() + label(b);
}
