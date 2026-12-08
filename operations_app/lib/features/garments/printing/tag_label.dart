import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:pezvo_operations/features/garments/domain/garment_models.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Label stock size. Real stock hasn't been chosen yet, so this is
/// configurable; the PDF has one page per label so a roll printer can take
/// it as-is.
class LabelSpec {
  final double widthMm;
  final double heightMm;
  const LabelSpec(this.widthMm, this.heightMm);

  static const presets = [
    LabelSpec(50, 25),
    LabelSpec(50, 30),
    LabelSpec(40, 30),
    LabelSpec(38, 25),
  ];
  static const fallback = LabelSpec(50, 25);
  static const _key = 'garment_label_spec_v1';

  String get label => '${_n(widthMm)} × ${_n(heightMm)} mm';
  static String _n(double v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toString();

  PdfPageFormat get format => PdfPageFormat(
    widthMm * PdfPageFormat.mm,
    heightMm * PdfPageFormat.mm,
    marginAll: 1.5 * PdfPageFormat.mm,
  );

  @override
  bool operator ==(Object other) =>
      other is LabelSpec &&
      other.widthMm == widthMm &&
      other.heightMm == heightMm;
  @override
  int get hashCode => Object.hash(widthMm, heightMm);

  static Future<LabelSpec> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      final v = p.getString(_key)?.split('x');
      if (v != null && v.length == 2) {
        final w = double.tryParse(v[0]), h = double.tryParse(v[1]);
        if (w != null && h != null && w >= 25 && h >= 15) {
          return LabelSpec(w, h);
        }
      }
    } catch (_) {}
    return fallback;
  }

  Future<void> save() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(_key, '${widthMm}x$heightMm');
    } catch (_) {}
  }
}

// Built-in PDF fonts are Latin-1 only; keep label text printable.
String _plain(String s) => s
    .replaceAll(RegExp(r'[^\x20-\x7E]'), '')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

/// One label per page:
///   [QR]  PEZVO
///         G-7KQ2M          (unique piece code, large)
///         #PZV-…-0088      (order reference)
///         Shirt · W+I      (short description + service)
/// The QR holds only `pezvo:v1:piece:<id>` — no customer data, no status.
Future<Uint8List> buildTagPdf(List<PieceModel> pieces, LabelSpec spec) async {
  final doc = pw.Document(title: 'Pezvo garment tags', author: 'Pezvo');
  final f = spec.format;
  final innerH = f.availableHeight;
  final qr = innerH.clamp(0, f.availableWidth * .48).toDouble();
  final scale = (spec.heightMm / 25).clamp(.8, 1.4);

  for (final p in pieces) {
    final desc = _plain([p.title, if (p.colour != null) p.colour!].join(', '));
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
              data: p.payload,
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
                  pw.Text(
                    'PEZVO',
                    style: pw.TextStyle(
                      fontSize: 6.5 * scale,
                      fontWeight: pw.FontWeight.bold,
                      letterSpacing: 1,
                    ),
                  ),
                  pw.FittedBox(
                    child: pw.Text(
                      p.pieceCode,
                      style: pw.TextStyle(
                        fontSize: 15 * scale,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                  ),
                  pw.Text(
                    '#${_plain(p.orderNumber)}',
                    maxLines: 1,
                    style: pw.TextStyle(fontSize: 6 * scale),
                  ),
                  pw.Text(
                    '${desc.isEmpty ? 'Garment' : desc} - ${p.routeAbbrev}',
                    maxLines: 1,
                    overflow: pw.TextOverflow.clip,
                    style: pw.TextStyle(fontSize: 6 * scale),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
  return doc.save();
}
