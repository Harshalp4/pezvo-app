// Pure logic behind the two "scan every tag" checks that happen after
// cleaning:
//   - Pack check (shop): every tag scanned into the bag before "Ready".
//   - Handover check (rider): every tag scanned at the customer's door.
// Both use the same API shapes (CheckListDto / CheckScanResultDto).
// No Flutter imports, so it is unit-tested directly.

import 'package:pezvo_operations/features/garments/domain/tag_check.dart';

/// One garment in a pack / handover check.
class CheckPiece {
  final String id;
  final String pieceCode;
  final String label;
  final String? colour;
  final bool done;
  final DateTime? doneAt;

  const CheckPiece({
    required this.id,
    required this.pieceCode,
    required this.label,
    this.colour,
    this.done = false,
    this.doneAt,
  });

  factory CheckPiece.fromJson(Map<String, dynamic> j) => CheckPiece(
    id: '${j['id'] ?? ''}',
    pieceCode: '${j['pieceCode'] ?? ''}',
    label: (j['label'] as String?)?.trim().isNotEmpty == true
        ? (j['label'] as String).trim()
        : 'Garment',
    colour: (j['colour'] as String?)?.trim().isNotEmpty == true
        ? (j['colour'] as String).trim()
        : null,
    done: j['done'] == true,
    doneAt: DateTime.tryParse('${j['doneAt'] ?? ''}'),
  );

  /// "Shirt, Blue"
  String get name => colour == null ? label : '$label, $colour';
}

List<CheckPiece> _pieces(Object? raw) => raw is List
    ? raw
          .whereType<Map>()
          .map((e) => CheckPiece.fromJson(Map<String, dynamic>.from(e)))
          .toList()
    : const [];

int _int(Object? v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}') ?? 0;

/// Tag-check mode: off | optional | required (anything else reads as off).
String normalizeCheckMode(Object? raw) {
  final m = '${raw ?? ''}'.trim().toLowerCase();
  return m == 'optional' || m == 'required' ? m : 'off';
}

class CheckList {
  final String orderId;
  final String orderNumber;

  /// False when the order has no garment tags: nothing to scan.
  final bool tagged;
  final String mode;
  final int done;
  final int total;
  final List<CheckPiece> pieces;

  const CheckList({
    required this.orderId,
    required this.orderNumber,
    required this.tagged,
    required this.mode,
    required this.done,
    required this.total,
    required this.pieces,
  });

  factory CheckList.fromJson(Map<String, dynamic> j) {
    final pieces = _pieces(j['pieces']);
    return CheckList(
      orderId: '${j['orderId'] ?? ''}',
      orderNumber: '${j['orderNumber'] ?? ''}',
      tagged: j['tagged'] == true,
      mode: normalizeCheckMode(j['mode']),
      done: j.containsKey('done')
          ? _int(j['done'])
          : pieces.where((p) => p.done).length,
      total: j.containsKey('total') ? _int(j['total']) : pieces.length,
      pieces: pieces,
    );
  }

  /// Something to scan at all.
  bool get hasTags => tagged && total > 0;
  bool get allDone => !hasTags || done >= total;
  int get remaining => hasTags ? (total - done).clamp(0, total) : 0;
  double get fraction => total == 0 ? 0 : (done / total).clamp(0, 1);

  List<CheckPiece> get todo => pieces.where((p) => !p.done).toList();
  List<CheckPiece> get scanned => pieces.where((p) => p.done).toList();

  /// Same list with the counts and pieces from a scan reply. A reply without
  /// pieces (e.g. "not a tag") leaves the list as it was.
  CheckList withScan(CheckScanResult r) {
    if (r.total <= 0 && r.pieces.isEmpty) return this;
    return CheckList(
      orderId: orderId,
      orderNumber: orderNumber,
      tagged: tagged,
      mode: mode,
      done: r.total > 0 ? r.done : done,
      total: r.total > 0 ? r.total : total,
      pieces: r.pieces.isNotEmpty ? r.pieces : pieces,
    );
  }

  /// A tag of THIS list that is already scanned (by short code, with or
  /// without the dash), so a repeat needs no network round trip.
  CheckPiece? alreadyDone(String raw) {
    final code = ScanDebouncer.normalize(raw);
    if (code.isEmpty) return null;
    final noDash = code.replaceAll('-', '');
    for (final p in pieces) {
      final pc = p.pieceCode.toUpperCase();
      if (pc.isEmpty) continue;
      if (pc == code || pc.replaceAll('-', '') == noDash) {
        return p.done ? p : null;
      }
    }
    return null;
  }
}

class CheckScanResult {
  /// ok | already | wrong_order | not_found | voided | not_a_tag | invalid
  final String outcome;
  final String message;
  final String? pieceCode;
  final int done;
  final int total;
  final List<CheckPiece> pieces;

  const CheckScanResult({
    required this.outcome,
    required this.message,
    this.pieceCode,
    this.done = 0,
    this.total = 0,
    this.pieces = const [],
  });

  factory CheckScanResult.fromJson(Map<String, dynamic> j) => CheckScanResult(
    outcome: '${j['outcome'] ?? 'invalid'}'.trim().toLowerCase(),
    message: '${j['message'] ?? ''}'.trim(),
    pieceCode: (j['pieceCode'] as String?)?.trim().isNotEmpty == true
        ? (j['pieceCode'] as String).trim()
        : null,
    done: _int(j['done']),
    total: _int(j['total']),
    pieces: _pieces(j['pieces']),
  );

  bool get ok => outcome == 'ok';
  bool get wrongOrder => outcome == 'wrong_order';
}

/// Words that differ between the two checks.
class CheckWording {
  /// "Pack check" / "Hand over"
  final String title;

  /// "packed" / "handed over"
  final String doneWord;

  /// Added after the server's wrong-order message.
  final String wrongOrderTip;

  const CheckWording({
    required this.title,
    required this.doneWord,
    required this.wrongOrderTip,
  });

  static const pack = CheckWording(
    title: 'Pack check',
    doneWord: 'packed',
    wrongOrderTip: 'Keep it out of this bag.',
  );

  static const handover = CheckWording(
    title: 'Hand over',
    doneWord: 'handed over',
    wrongOrderTip: 'Do not give this one to the customer.',
  );

  /// "3 of 5 packed"
  String progress(int done, int total) => '$done of $total $doneWord';

  String _cap(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

  /// One short message for a scan reply. Wrong order is the loud one.
  ScanNote noteFor(CheckScanResult r, {CheckPiece? piece}) {
    final p =
        piece ??
        (r.pieceCode == null
            ? null
            : r.pieces
                  .where(
                    (x) =>
                        x.pieceCode.toUpperCase() == r.pieceCode!.toUpperCase(),
                  )
                  .firstOrNull);
    final what = p != null
        ? ' ${p.pieceCode} · ${p.name}'
        : (r.pieceCode != null ? ' ${r.pieceCode}' : '');
    return switch (r.outcome) {
      'ok' => ScanNote(ScanTone.ok, '${_cap(doneWord)}:$what'),
      'already' => ScanNote(ScanTone.info, 'Already $doneWord:$what'),
      'wrong_order' => ScanNote(
        ScanTone.problem,
        '${r.message.isEmpty ? 'This tag is from another order.' : r.message} $wrongOrderTip',
      ),
      'not_found' => ScanNote(
        ScanTone.problem,
        r.message.isEmpty ? 'Tag not found. Check the code.' : r.message,
      ),
      'voided' => ScanNote(
        ScanTone.problem,
        r.message.isEmpty ? 'This tag was cancelled.' : r.message,
      ),
      _ => ScanNote(
        ScanTone.problem,
        r.message.isEmpty ? 'That code is not a Pezvo tag.' : r.message,
      ),
    };
  }
}

/// What a check screen lets staff do.
enum CheckGate {
  /// No tags or the check is off: skip the screen entirely.
  none,

  /// Scan if you can; "Continue without scanning" is allowed.
  optional,

  /// Every tag must be scanned before going on.
  required,
}

/// Handover follows the server setting; untagged orders never need it.
CheckGate handoverGate(CheckList l) {
  if (!l.hasTags || l.mode == 'off') return CheckGate.none;
  return l.mode == 'required' ? CheckGate.required : CheckGate.optional;
}

/// Pack check is always required for tagged orders.
CheckGate packGate(CheckList l) =>
    l.hasTags ? CheckGate.required : CheckGate.none;

/// The main "Continue" / "Mark Ready" button is enabled.
bool canFinishCheck(CheckList l, CheckGate g) =>
    g != CheckGate.required || l.allDone;

/// "Continue without scanning" is shown.
bool canSkipCheck(CheckList l, CheckGate g) =>
    g == CheckGate.optional && !l.allDone;

/// Server refused "Ready" because tags weren't pack-scanned.
bool isPackCheckRefusal(String? message) =>
    message != null && message.trimLeft().startsWith('Pack check:');

/// Server refused confirm-delivery because tags weren't scanned at handover.
bool isHandoverRefusal(String? message) =>
    message != null &&
    message.trimLeft().startsWith('Scan every garment tag at handover');
