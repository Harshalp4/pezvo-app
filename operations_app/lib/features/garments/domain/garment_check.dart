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

  /// Checked by hand (no scan), e.g. the tag was unreadable.
  final bool manual;

  /// Held back: reported missing (or closed as lost). Not counted in
  /// done / total, and never blocks the check.
  final bool missing;

  /// Closed as lost by the admin (implies [missing]).
  final bool lost;

  /// Free-text description from intake ("Blue kurta with gold border").
  final String? description;

  /// First intake photo (signed URL), to find the garment by eye.
  final String? photoUrl;
  final String? careLevel;

  const CheckPiece({
    required this.id,
    required this.pieceCode,
    required this.label,
    this.colour,
    this.done = false,
    this.doneAt,
    this.manual = false,
    this.missing = false,
    this.lost = false,
    this.description,
    this.photoUrl,
    this.careLevel,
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
    manual: _bool(j['manual']),
    missing: _bool(j['missing']) || _bool(j['lost']),
    lost: _bool(j['lost']),
    description: _str(j['description']),
    photoUrl: _str(j['photoUrl']),
    careLevel: _str(j['careLevel']),
  );

  /// Can still be scanned / confirmed in this check.
  bool get isTodo => !done && !missing;

  /// Short status shown on the row: "✓ by hand", "Missing", "Lost", or null.
  String? get statusText => lost
      ? 'Lost'
      : missing
      ? 'Missing'
      : (done && manual ? '✓ by hand' : null);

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

bool _bool(Object? v) => v == true || v == 'true';

String? _str(Object? v) {
  if (v is! String) return null;
  final t = v.trim();
  return t.isEmpty ? null : t;
}

/// "1 item" / "2 items"
String itemsWord(int n) => n == 1 ? '1 item' : '$n items';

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

  /// Pieces held back (missing / lost). Not in [done] / [total].
  final int missing;

  /// Server note for the held-back pieces (handover: what to tell the
  /// customer). Null when nothing is held back or on an older server.
  final String? note;

  const CheckList({
    required this.orderId,
    required this.orderNumber,
    required this.tagged,
    required this.mode,
    required this.done,
    required this.total,
    required this.pieces,
    this.missing = 0,
    this.note,
  });

  factory CheckList.fromJson(Map<String, dynamic> j) {
    final pieces = _pieces(j['pieces']);
    final counted = pieces.where((p) => !p.missing);
    return CheckList(
      orderId: '${j['orderId'] ?? ''}',
      orderNumber: '${j['orderNumber'] ?? ''}',
      tagged: j['tagged'] == true,
      mode: normalizeCheckMode(j['mode']),
      done: j.containsKey('done')
          ? _int(j['done'])
          : counted.where((p) => p.done).length,
      total: j.containsKey('total') ? _int(j['total']) : counted.length,
      pieces: pieces,
      missing: j.containsKey('missing')
          ? _int(j['missing'])
          : pieces.where((p) => p.missing).length,
      note: _str(j['note']),
    );
  }

  /// Something to scan at all.
  bool get hasTags => tagged && total > 0;
  bool get allDone => !hasTags || done >= total;
  int get remaining => hasTags ? (total - done).clamp(0, total) : 0;
  double get fraction => total == 0 ? 0 : (done / total).clamp(0, 1);

  List<CheckPiece> get todo => pieces.where((p) => p.isTodo).toList();
  List<CheckPiece> get scanned =>
      pieces.where((p) => p.done && !p.missing).toList();

  /// Missing / lost pieces, shown apart and never blocking.
  List<CheckPiece> get heldBack => pieces.where((p) => p.missing).toList();

  /// Same list with the counts and pieces from a scan reply. A reply without
  /// pieces (e.g. "not a tag") leaves the list as it was.
  CheckList withScan(CheckScanResult r) {
    if (r.total <= 0 && r.pieces.isEmpty) return this;
    final fresh = r.pieces.isNotEmpty;
    return CheckList(
      orderId: orderId,
      orderNumber: orderNumber,
      tagged: tagged,
      mode: mode,
      // total can drop to 0 when every piece is held back.
      done: r.total > 0 || fresh ? r.done : done,
      total: r.total > 0 || fresh ? r.total : total,
      pieces: fresh ? r.pieces : pieces,
      missing: fresh ? r.missing : missing,
      note: fresh ? r.note : note,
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
  final int missing;
  final String? note;

  const CheckScanResult({
    required this.outcome,
    required this.message,
    this.pieceCode,
    this.done = 0,
    this.total = 0,
    this.pieces = const [],
    this.missing = 0,
    this.note,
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
    missing: _int(j['missing']),
    note: _str(j['note']),
  );

  bool get ok => outcome == 'ok';
  bool get wrongOrder => outcome == 'wrong_order';
}

/// Sound / vibration for a scan reply. Only a tag that must NOT go in is
/// loud; the bag label is a neutral nudge, not an error.
({ScanTone tone, bool loud}) cueForOutcome(String outcome) =>
    switch (outcome) {
      'ok' || 'found' || 'manual_ok' => (tone: ScanTone.ok, loud: false),
      'already' ||
      'bag_label' ||
      'found_other_order' ||
      'missing_marked' => (tone: ScanTone.info, loud: false),
      'wrong_order' => (tone: ScanTone.problem, loud: true),
      _ => (tone: ScanTone.problem, loud: false),
    };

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

  bool get _isPack => doneWord == 'packed';

  /// Red line under the progress when pieces are held back, or null.
  /// Pack: "1 item missing — it won't block packing". Handover: the
  /// server's note (what to tell the customer), with a local fallback.
  String? missingLine(int missing, {String? note}) {
    if (missing <= 0) return null;
    if (_isPack) return "${itemsWord(missing)} missing — it won't block packing";
    return note ??
        "${itemsWord(missing)} held back (missing) — tell the customer we're looking for it.";
  }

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
      'bag_label' => ScanNote(
        ScanTone.info,
        r.message.isEmpty
            ? "That's the bag label — scan the garment tags."
            : r.message,
      ),
      'found' => ScanNote(
        ScanTone.ok,
        r.message.isEmpty ? 'Found and $doneWord:$what' : r.message,
      ),
      'found_other_order' => ScanNote(
        ScanTone.info,
        r.message.isEmpty
            ? 'Found — this garment belongs to another order. $wrongOrderTip'
            : r.message,
      ),
      'manual_ok' => ScanNote(
        ScanTone.ok,
        r.message.isEmpty ? '${_cap(doneWord)} by hand:$what' : r.message,
      ),
      'missing_marked' => ScanNote(
        ScanTone.info,
        r.message.isEmpty ? 'Marked missing:$what' : r.message,
      ),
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
