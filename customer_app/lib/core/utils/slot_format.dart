/// Customer-facing pickup-time wording, shared by every screen so the app
/// never shows raw values like "2026-12-01 · 16:00:00 – 18:00:00".
///
/// * [friendlyTimeRange]: "6–8 PM", "11 AM–1 PM", "10:30–11:30 AM"
/// * [friendlyDay]: "Today", "Tomorrow", "Sat 6 Dec"
/// * [friendlySlot]: "Today · 4–6 PM", "Sat 6 Dec · 8–10 AM"
library;

const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// Parses "18:00", "18:00:00" or "06:00 PM" into 24-hour (hour, minute).
(int, int)? parseClock(String t) {
  final bits = t.trim().split(RegExp(r'\s+'));
  final p = bits.first.split(':');
  if (p.length < 2) return null;
  var h = int.tryParse(p[0]);
  final m = int.tryParse(p[1]);
  if (h == null || m == null) return null;
  final period = bits.length > 1 ? bits[1].toUpperCase() : '';
  if (period == 'PM' && h != 12) h += 12;
  if (period == 'AM' && h == 12) h = 0;
  return (h, m);
}

/// "6–8 PM" / "11 AM–1 PM". Returns null if either time can't be read.
String? friendlyTimeRange(String start, String end) {
  final a = parseClock(start), b = parseClock(end);
  if (a == null || b == null) return null;
  String h(int x) => '${x % 12 == 0 ? 12 : x % 12}';
  String m(int x) => x == 0 ? '' : ':${x.toString().padLeft(2, '0')}';
  String ap(int x) => x < 12 ? 'AM' : 'PM';
  return ap(a.$1) == ap(b.$1)
      ? '${h(a.$1)}${m(a.$2)}–${h(b.$1)}${m(b.$2)} ${ap(b.$1)}'
      : '${h(a.$1)}${m(a.$2)} ${ap(a.$1)}–${h(b.$1)}${m(b.$2)} ${ap(b.$1)}';
}

/// "Today", "Tomorrow", "Yesterday", else "Sat 6 Dec".
String friendlyDay(DateTime d, {DateTime? now}) {
  final n = now ?? DateTime.now();
  final diff =
      DateTime(
        d.year,
        d.month,
        d.day,
      ).difference(DateTime(n.year, n.month, n.day)).inDays;
  if (diff == 0) return 'Today';
  if (diff == 1) return 'Tomorrow';
  if (diff == -1) return 'Yesterday';
  return '${_days[d.weekday - 1]} ${d.day} ${_months[d.month - 1]}';
}

/// "Today · 4–6 PM". Falls back to whatever parts are readable.
String friendlySlot(String date, String start, String end, {DateTime? now}) {
  final range =
      friendlyTimeRange(start, end) ??
      [start, end].where((s) => s.isNotEmpty).join(' – ');
  final d = DateTime.tryParse(date);
  if (d == null) return date.isEmpty ? range : '$date · $range';
  return '${friendlyDay(d, now: now)} · $range';
}

/// The order list's server string ("2026-12-01 16:00-18:00") made friendly.
/// Anything it can't read is returned unchanged.
String friendlySlotDisplay(String raw, {DateTime? now}) {
  final m = RegExp(
    r'(\d{4}-\d{2}-\d{2})\D+(\d{1,2}:\d{2}(?::\d{2})?(?:\s?[AP]M)?)\s*[-–]\s*(\d{1,2}:\d{2}(?::\d{2})?(?:\s?[AP]M)?)',
    caseSensitive: false,
  ).firstMatch(raw);
  if (m == null) return raw;
  return friendlySlot(m[1]!, m[2]!, m[3]!, now: now);
}
