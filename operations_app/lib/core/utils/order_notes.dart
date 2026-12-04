/// Splits an order's `specialInstructions` into the services the customer
/// chose and the free-text note.
///
/// The customer app puts the chosen services on the first line, e.g.
///   "Sending: Dry Clean, Home Linen\nPlease don't fold the saree"
/// Older orders have no such line; then [sending] is empty and [note] is the
/// whole text.
class OrderNotes {
  final List<String> sending;
  final String? note;

  const OrderNotes({this.sending = const [], this.note});

  static final RegExp _sendingLine = RegExp(r'^\s*sending\s*:\s*(.*)$', caseSensitive: false);

  factory OrderNotes.parse(String? raw) {
    if (raw == null || raw.trim().isEmpty) return const OrderNotes();
    final lines = raw.replaceAll('\r\n', '\n').split('\n');
    final first = _sendingLine.firstMatch(lines.first);
    if (first == null) return OrderNotes(note: raw.trim());

    final services = first
        .group(1)!
        .split(',')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    final rest = lines.skip(1).join('\n').trim();
    return OrderNotes(sending: services, note: rest.isEmpty ? null : rest);
  }

  bool get hasSending => sending.isNotEmpty;
  bool get hasNote => note != null && note!.isNotEmpty;
}
