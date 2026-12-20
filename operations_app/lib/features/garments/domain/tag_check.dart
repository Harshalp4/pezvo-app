// Pure logic behind "Scan to check": debouncing repeated reads, progress,
// and turning a server verify result into one short inline message.
// No Flutter imports, so it is unit-tested directly.

import 'package:pezvo_operations/features/garments/domain/garment_models.dart';

/// Drops the same code read again within [window]. A camera holding a tag
/// in view reports it many times a second; some handheld scanners also
/// double-send. A DIFFERENT code is always accepted at once.
class ScanDebouncer {
  final Duration window;
  String? _last;
  DateTime _lastAt = DateTime.fromMillisecondsSinceEpoch(0);

  ScanDebouncer({this.window = const Duration(seconds: 3)});

  /// Case/space-insensitive key; "g-7kq2m " and "G-7KQ2M" are the same tag.
  static String normalize(String raw) => raw.trim().toUpperCase();

  /// True when [raw] should be handled now. Records it as the last code.
  bool accept(String raw, DateTime now) {
    final code = normalize(raw);
    if (code.isEmpty) return false;
    if (code == _last && now.difference(_lastAt) < window) return false;
    _last = code;
    _lastAt = now;
    return true;
  }

  /// Restart the window (call when handling a code finishes, so a slow
  /// network reply doesn't let the still-visible tag through again).
  void touch(DateTime now) {
    if (_last != null) _lastAt = now;
  }

  /// Forget the last code, e.g. after a deliberate typed entry.
  void reset() {
    _last = null;
    _lastAt = DateTime.fromMillisecondsSinceEpoch(0);
  }
}

/// Collects keystrokes from a keyboard-mode (HID) barcode scanner. Scanners
/// "type" fast and finish with Enter; a pause longer than [gap] starts a new
/// code, so stray key presses don't glue onto the next scan.
class KeyboardWedgeBuffer {
  final Duration gap;
  final int minLength;
  final StringBuffer _buf = StringBuffer();
  DateTime _lastKey = DateTime.fromMillisecondsSinceEpoch(0);

  KeyboardWedgeBuffer({
    this.gap = const Duration(milliseconds: 300),
    this.minLength = 4,
  });

  bool get isEmpty => _buf.isEmpty;

  /// Add one printable character.
  void addChar(String ch, DateTime now) {
    if (now.difference(_lastKey) > gap) _buf.clear();
    _lastKey = now;
    if (ch.length == 1 && ch.codeUnitAt(0) >= 32 && ch.codeUnitAt(0) != 127) {
      _buf.write(ch);
    }
  }

  /// Enter pressed: the finished code, or null if too short / stale.
  String? enter(DateTime now) {
    final stale = now.difference(_lastKey) > gap;
    final code = _buf.toString().trim();
    _buf.clear();
    _lastKey = now;
    if (stale || code.length < minLength) return null;
    return code;
  }
}

/// Finds the piece of THIS order a code refers to (short code, short code
/// without the dash, or the full QR payload). Null if it isn't one of them;
/// the server then explains (wrong order, unknown, voided…).
PieceModel? matchPiece(Iterable<PieceModel> pieces, String raw) {
  final code = ScanDebouncer.normalize(raw);
  if (code.isEmpty) return null;
  final noDash = code.replaceAll('-', '');
  for (final p in pieces) {
    final pc = p.pieceCode.toUpperCase();
    if (pc == code || pc.replaceAll('-', '') == noDash) return p;
    if (p.payload.isNotEmpty && p.payload.toUpperCase() == code) return p;
  }
  return null;
}

/// "9 / 13 checked" and the list of what's still missing.
class TagCheckProgress {
  final List<PieceModel> remaining;
  final List<PieceModel> checked;

  /// Pieces on the bill (what should have a tag).
  final int expected;

  const TagCheckProgress._(this.remaining, this.checked, this.expected);

  factory TagCheckProgress.of(GarmentOrder? o) {
    final active = o?.activePieces ?? const <PieceModel>[];
    return TagCheckProgress._(
      active.where((p) => !p.isVerified).toList(),
      active.where((p) => p.isVerified).toList(),
      o?.summary.expected ?? 0,
    );
  }

  int get total => remaining.length + checked.length;
  int get done => checked.length;
  bool get allChecked => total > 0 && remaining.isEmpty;
  double get fraction => total == 0 ? 0 : done / total;
  String get label => '$done / $total checked';

  /// Top-level (non-part) tags made so far vs pieces on the bill. Parts
  /// (e.g. a suit's trousers) get extra tags, so this uses lines' pieces.
  int get tagged =>
      [...remaining, ...checked].where((p) => !p.isComponent).length;

  /// "Tags 13/13 · Checked 9/13"
  String get summaryLine =>
      'Tags $tagged/${expected == 0 ? tagged : expected} · Checked $done/$total';
}

enum ScanTone { ok, info, problem }

/// One inline message under the camera. Never a dialog: staff keep scanning.
class ScanNote {
  final ScanTone tone;
  final String message;
  const ScanNote(this.tone, this.message);
}

String pieceName(PieceModel p) =>
    p.isComponent ? (p.componentLabel ?? p.title) : p.title;

/// "Found — this belongs to PZV-…" (a missing garment was scanned).
bool isFoundMessage(String? m) {
  final t = (m ?? '').trimLeft();
  return t.startsWith('Found —') || t.startsWith('Found -');
}

/// The order bag label was scanned where a garment tag was expected.
bool isBagLabelMessage(String? m) =>
    (m ?? '').toLowerCase().contains('bag label');

ScanNote noteForVerify(VerifyResult r) {
  final p = r.piece;
  final what = p == null
      ? ''
      : ' ${p.pieceCode} · ${pieceName(p)}${p.colour == null ? '' : ', ${p.colour}'}';
  // Scanning a garment that was reported missing marks it found; the
  // server's message says which order it belongs to. Show it as is.
  if (isFoundMessage(r.message)) {
    return ScanNote(r.ok ? ScanTone.ok : ScanTone.info, r.message.trim());
  }
  if (isBagLabelMessage(r.message)) {
    return ScanNote(ScanTone.info, r.message.trim());
  }
  return switch (r.outcome) {
    'verified' => ScanNote(ScanTone.ok, 'Checked$what'),
    'already' => ScanNote(
      ScanTone.info,
      p == null ? r.message : 'Already checked:$what',
    ),
    'wrong_order' => ScanNote(
      ScanTone.problem,
      '${r.message} Put this garment aside.',
    ),
    _ => ScanNote(
      ScanTone.problem,
      r.message.isEmpty ? 'That code is not a Pezvo tag.' : r.message,
    ),
  };
}

/// Instant local answer for a tag of this order that is already checked,
/// so a second scan needs no network round trip.
ScanNote? localDuplicateNote(GarmentOrder? o, String code) {
  if (o == null) return null;
  final p = matchPiece(o.activePieces, code);
  if (p == null || !p.isVerified) return null;
  return ScanNote(
    ScanTone.info,
    'Already checked: ${p.pieceCode} · ${pieceName(p)}',
  );
}
