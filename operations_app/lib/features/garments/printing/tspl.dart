import 'dart:convert';

import 'package:pezvo_operations/features/garments/printing/tag_label_data.dart';

/// TSPL (TSC / Xprinter / most budget Bluetooth label printers) command
/// builder for garment tags. Pure Dart: no I/O, fully unit-tested.
///
/// Layout (203 dpi = 8 dots per mm), e.g. 50 x 25 mm:
///
///   G-7KQ2M            Ravi
///                      Due 12 Dec
///   ||| ||| | |||| || ||  (Code128 of the short code)
///   #PZV-20261208-0001   PREMIUM   (care level, when the line has one)
///   Shirt, Blue - W+I
///
/// On narrow labels (40 x 30 mm) the name / due date move to a last line.
class TsplLabelBuilder {
  final double widthMm;
  final double heightMm;
  final int dotsPerMm;

  /// Gap between labels on the roll (die-cut stock). 0 for continuous.
  final double gapMm;

  /// 1-15. Higher = darker; laundry-rated synthetic stock usually wants 8-10.
  final int density;

  /// Print speed in inches per second.
  final int speed;

  const TsplLabelBuilder({
    required this.widthMm,
    required this.heightMm,
    this.dotsPerMm = 8,
    this.gapMm = 2,
    this.density = 8,
    this.speed = 4,
  });

  int get widthDots => (widthMm * dotsPerMm).round();
  int get heightDots => (heightMm * dotsPerMm).round();
  int get _margin => (1.5 * dotsPerMm).round();

  // Built-in TSPL bitmap fonts: name -> (char width, char height) in dots.
  static const _fonts = {
    '2': (12, 20),
    '3': (16, 24),
    '4': (24, 32),
    '5': (32, 48),
  };

  /// Commands sent once per job.
  String header() => [
    'SIZE ${_n(widthMm)} mm,${_n(heightMm)} mm',
    'GAP ${_n(gapMm)} mm,0 mm',
    'DIRECTION 1,0',
    'REFERENCE 0,0',
    'OFFSET 0 mm',
    'SET TEAR ON',
    'DENSITY $density',
    'SPEED $speed',
    'CODEPAGE 437',
  ].map((l) => '$l\r\n').join();

  /// Commands for one tag (CLS ... PRINT 1,1).
  String label(TagLabelData t) {
    final w = widthDots, h = heightDots, m = _margin;
    final out = <String>['CLS'];
    var y = m;

    // 1. Short code, as large as fits.
    final code = sanitize(t.pieceCode);
    final codeFont = _fits('5', code.length, w - 2 * m) ? '5' : '4';
    final (cw, ch) = _fonts[codeFont]!;
    out.add(_text(m, y, codeFont, code));

    // 2. Name / due date beside the code when there's room, else at the end.
    final name = t.customerFirstName == null
        ? null
        : sanitize(t.customerFirstName!);
    final due = t.dueAt == null ? null : shortDueDate(t.dueAt!);
    final side = <String>[
      if (name != null && name.isNotEmpty) name,
      if (due != null) 'Due $due',
    ];
    final sideX = m + code.length * cw + dotsPerMm;
    final sideChars = (w - m - sideX) ~/ _fonts['2']!.$1;
    // Beside the code only if the date fits whole ("Due 12 Dec", or just
    // "12 Dec" when tight); a long first name may be shortened.
    final inlineDue = due == null
        ? null
        : ('Due $due'.length <= sideChars
              ? 'Due $due'
              : (due.length <= sideChars ? due : null));
    final sideInline =
        side.isEmpty || (sideChars >= 5 && (due == null || inlineDue != null));
    if (side.isNotEmpty && sideInline) {
      final inline = [if (name != null && name.isNotEmpty) name, ?inlineDue];
      for (var i = 0; i < inline.length; i++) {
        out.add(_text(sideX, y + 2 + i * 24, '2', _clip(inline[i], sideChars)));
      }
    }
    y += ch + 6;

    // 3. Code128 barcode fills the space left above the text lines.
    final bottomLines = 2 + (sideInline ? 0 : 1);
    final barH = (h - m - y - bottomLines * 24 - 4).clamp(32, 120);
    final narrow = code128Narrow(code, w - 2 * m);
    final barW = code128Modules(code) * narrow;
    final barX = ((w - barW) / 2).round().clamp(m, w);
    out.add('BARCODE $barX,$y,"128",$barH,0,0,$narrow,$narrow,"${_q(code)}"');
    y += barH + 6;

    // 4. Order number and item, clipped to the label width. The care level
    //    (REGULAR / PREMIUM / EXPRESS) sits at the right end of the order
    //    line and is never clipped; EXPRESS prints inverted.
    final fw = _fonts['2']!.$1;
    final lineChars = (w - 2 * m) ~/ fw;
    final level = t.careLevelText == null ? null : sanitize(t.careLevelText!);
    var orderChars = lineChars;
    if (level != null && level.isNotEmpty) {
      final levelW = level.length * fw;
      final levelX = w - m - levelW;
      out.add(_text(levelX, y, '2', level));
      if (t.isExpressCare) {
        out.add('REVERSE ${levelX - 2},${y - 1},${levelW + 4},22');
      }
      orderChars = ((levelX - m) ~/ fw) - 1;
    }
    final orderText = '#${sanitize(t.orderNumber)}';
    out.add(
      _text(
        m,
        y,
        '2',
        orderChars == lineChars
            ? _clip(orderText, orderChars)
            : _clipKeepTail(orderText, orderChars),
      ),
    );
    y += 24;
    final item = sanitize(t.itemName);
    out.add(
      _text(m, y, '2', _clip(item.isEmpty ? 'Garment' : item, lineChars)),
    );
    if (!sideInline) {
      y += 24;
      out.add(_text(m, y, '2', _clip(side.join('  '), lineChars)));
    }

    out.add('PRINT 1,1');
    return out.map((l) => '$l\r\n').join();
  }

  /// Whole job: header + one block per tag.
  String job(List<TagLabelData> tags) => header() + tags.map(label).join();

  /// Bytes ready for the printer (ASCII; anything else was sanitised away).
  List<int> jobBytes(List<TagLabelData> tags) => toBytes(job(tags));

  /// Commands are built from sanitised ASCII; anything else becomes '?'.
  static List<int> toBytes(String commands) =>
      ascii.encode(commands.replaceAll(RegExp(r'[^\x00-\x7F]'), '?'));

  /// A one-off label for checking stock alignment and darkness.
  String testLabel() =>
      header() +
      label(
        TagLabelData(
          pieceCode: 'G-TEST1',
          payload: '',
          orderNumber: 'TEST PRINT',
          itemName: '${_n(widthMm)} x ${_n(heightMm)} mm label',
          customerFirstName: 'Pezvo',
          dueAt: DateTime.now(),
        ),
      );

  // ── helpers ───────────────────────────────────────────────────────────

  bool _fits(String font, int chars, int room) =>
      chars * _fonts[font]!.$1 <= room;

  String _text(int x, int y, String font, String s) =>
      'TEXT $x,$y,"$font",0,1,1,"${_q(s)}"';

  static String _clip(String s, int max) =>
      max <= 0 ? '' : (s.length <= max ? s : s.substring(0, max));

  /// Keeps the end of an order number ("#…-0001" -> "#20261208-0001") when
  /// the care level takes room: the tail is what tells orders apart.
  static String _clipKeepTail(String s, int max) {
    if (max <= 0) return '';
    if (s.length <= max) return s;
    if (max == 1) return s.substring(0, 1);
    return '#${s.substring(s.length - (max - 1))}';
  }

  /// TSPL strings can't hold a raw double quote; `\["]` is its escape.
  static String _q(String s) => s.replaceAll('"', r'\["]');

  static String _n(double v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toString();

  /// Printable ASCII only (bitmap fonts have no other glyphs); collapses
  /// whitespace and maps common punctuation.
  static String sanitize(String s) => s
      .replaceAll(RegExp('[‘’]'), "'")
      .replaceAll(RegExp('[“”]'), '"')
      .replaceAll(RegExp('[–—]'), '-')
      .replaceAll('·', '-')
      .replaceAll(RegExp(r'[^\x20-\x7E]'), '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  /// Width of a Code128 (subset B) symbol in modules, without quiet zones:
  /// start (11) + 11 per char + checksum (11) + stop (13).
  static int code128Modules(String data) => 11 * data.length + 35;

  /// Widest module (in dots, 1-3) that still leaves ~10-module quiet zones.
  static int code128Narrow(String data, int roomDots) =>
      (roomDots ~/ (code128Modules(data) + 20)).clamp(1, 3);
}
