// Slot / area / care filters, sort and slot grouping for ops lists (shop
// board and rider job list). Pure Dart so it can be unit tested; screens map
// their own models to [OpsTags] and call these helpers.

import 'package:pezvo_operations/core/care/care_levels.dart';

// ── Slots ───────────────────────────────────────────────────────────────────

/// A pickup slot: optional date ("2026-12-07") plus start/end minutes of day.
class OpsSlot {
  final String? date;
  final int startMin;
  final int endMin;

  const OpsSlot({this.date, required this.startMin, required this.endMin});

  /// Stable identity used by filter chips.
  String get key => '${date ?? ''}|$startMin-$endMin';

  /// Slot from "HH:mm" start/end (rider jobs) or an "HH:mm-HH:mm" range
  /// (shop board). Null when nothing usable was sent.
  static OpsSlot? parse({
    String? date,
    String? start,
    String? end,
    String? range,
  }) {
    var s = _minutes(start);
    var e = _minutes(end);
    if ((s == null || e == null) && range != null) {
      final parts = range.split(RegExp(r'\s*[-–]\s*'));
      if (parts.length == 2) {
        s ??= _minutes(parts[0]);
        e ??= _minutes(parts[1]);
      }
    }
    if (s == null) return null;
    final d = date?.trim();
    return OpsSlot(
      date: d == null || d.isEmpty ? null : (d.length >= 10 ? d.substring(0, 10) : d),
      startMin: s,
      endMin: e ?? s,
    );
  }

  static int? _minutes(String? hhmm) {
    if (hhmm == null) return null;
    final m = RegExp(r'^\s*(\d{1,2}):(\d{2})').firstMatch(hhmm);
    if (m == null) return null;
    final h = int.parse(m.group(1)!);
    final min = int.parse(m.group(2)!);
    if (h > 24 || min > 59) return null;
    return h * 60 + min;
  }

  DateTime? _day() => date == null ? null : DateTime.tryParse(date!);

  /// Is this slot on [now]'s calendar day? Slots without a date count as today.
  bool isOn(DateTime now) {
    final d = _day();
    if (d == null) return true;
    return d.year == now.year && d.month == now.month && d.day == now.day;
  }

  /// Day offset from [now] (0 = today, -1 = yesterday). Undated = 0.
  int dayOffset(DateTime now) {
    final d = _day();
    if (d == null) return 0;
    return DateTime(d.year, d.month, d.day)
        .difference(DateTime(now.year, now.month, now.day))
        .inDays;
  }

  /// Slot start as a local time (undated slots are placed on [now]'s day).
  DateTime startAt(DateTime now) {
    final d = _day() ?? now;
    return DateTime(d.year, d.month, d.day).add(Duration(minutes: startMin));
  }

  DateTime endAt(DateTime now) {
    final d = _day() ?? now;
    return DateTime(d.year, d.month, d.day).add(Duration(minutes: endMin));
  }

  /// "8–10 AM", "11 AM–1 PM", "8:30–10 AM".
  String get timeLabel => slotRangeLabel(startMin, endMin);

  /// Time label, with the day in front when it isn't today:
  /// "Tomorrow 8–10 AM", "Yesterday 2–4 PM", "12 Dec 8–10 AM".
  String label(DateTime now) {
    final off = dayOffset(now);
    if (off == 0) return timeLabel;
    if (off == 1) return 'Tomorrow $timeLabel';
    if (off == -1) return 'Yesterday $timeLabel';
    final d = _day()!;
    return '${d.day} ${_months[d.month - 1]} $timeLabel';
  }

  /// "Today", "Tomorrow", "Yesterday" or "Mon 22 Dec". Null when undated.
  String? dayLabel(DateTime now) {
    final d = _day();
    if (d == null) return null;
    final off = dayOffset(now);
    if (off == 0) return 'Today';
    if (off == 1) return 'Tomorrow';
    if (off == -1) return 'Yesterday';
    return '${_weekdays[d.weekday - 1]} ${d.day} ${_months[d.month - 1]}';
  }

  /// Day and time for a card line: "Mon 22 Dec · 10 AM–12 PM",
  /// "Tomorrow · 8–10 AM" (time only when undated).
  String fullLabel(DateTime now) {
    final day = dayLabel(now);
    return day == null ? timeLabel : '$day · $timeLabel';
  }
}

const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

String _clock(int minutes, {bool withPeriod = true}) {
  final m = minutes % (24 * 60);
  final h24 = m ~/ 60;
  final mm = m % 60;
  final h12 = h24 % 12 == 0 ? 12 : h24 % 12;
  final t = mm == 0 ? '$h12' : '$h12:${mm.toString().padLeft(2, '0')}';
  return withPeriod ? '$t ${h24 < 12 ? 'AM' : 'PM'}' : t;
}

/// "8–10 AM" (same half of day) or "11 AM–1 PM".
String slotRangeLabel(int startMin, int endMin) {
  if (endMin <= startMin) return _clock(startMin);
  final samePeriod = (startMin % 1440 < 720) == (endMin % 1440 < 720) &&
      endMin % 1440 != 0;
  if (samePeriod) return '${_clock(startMin, withPeriod: false)}–${_clock(endMin)}';
  return '${_clock(startMin)}–${_clock(endMin)}';
}

/// "6 PM", "6:30 PM"; "Tomorrow 6 PM" / "Mon 6 PM" when not today.
String dueTimeLabel(DateTime due, DateTime now) {
  final t = _clock(due.hour * 60 + due.minute);
  final off = DateTime(due.year, due.month, due.day)
      .difference(DateTime(now.year, now.month, now.day))
      .inDays;
  if (off == 0) return t;
  if (off == 1) return 'Tomorrow $t';
  if (off == -1) return 'Yesterday $t';
  const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  if (off > 1 && off < 7) return '${days[due.weekday - 1]} $t';
  return '${due.day} ${_months[due.month - 1]} $t';
}

// ── Area ────────────────────────────────────────────────────────────────────

const _genericAreas = {
  'kalyan', 'dombivli', 'thane', 'mumbai', 'navi mumbai', 'maharashtra',
};

/// Trim, collapse spaces, Title Case. Null when blank. Same as the API's
/// OrderArea.Normalize so chips group the same way.
String? normalizeArea(String? v) {
  if (v == null) return null;
  var s = v.trim().replaceAll(RegExp(r'\s+'), ' ');
  s = s.replaceAll(RegExp(r'^[\s,.\-]+|[\s,.\-]+$'), '');
  if (s.isEmpty) return null;
  return s
      .toLowerCase()
      .split(' ')
      .map((w) => w.isEmpty ? w : w[0].toUpperCase() + w.substring(1))
      .join(' ');
}

/// Area for an order: the API's `area` when sent; otherwise (older API) the
/// same rule without the zone: city unless generic, else addressLine2, else
/// whatever there is.
String? deriveArea({String? apiArea, String? city, String? addressLine2}) {
  final a = normalizeArea(apiArea);
  if (a != null) return a;
  final cands = [normalizeArea(city), normalizeArea(addressLine2)]
      .whereType<String>()
      .toList();
  if (cands.isEmpty) return null;
  return cands.firstWhere(
    (c) => !_genericAreas.contains(c.toLowerCase()),
    orElse: () => cands.first,
  );
}

// ── Tags + filter ───────────────────────────────────────────────────────────

/// What the filters, sort and grouping need to know about one list row.
class OpsTags {
  final CareKind care;
  final OpsSlot? slot;
  final String? area;
  final int premiumCount;
  final int totalCount;

  const OpsTags({
    this.care = CareKind.regular,
    this.slot,
    this.area,
    this.premiumCount = 0,
    this.totalCount = 0,
  });
}

enum CareFilter {
  all,

  /// Premium only (shop CARE chip).
  premium,
  express,

  /// Premium or Express (rider "Premium only" toggle).
  premiumOrExpress,
}

/// Special slot chip value: the current slot and the one after it.
const kNowNextSlot = '__now_next__';

class OpsListFilter {
  /// Null = all slots; [kNowNextSlot]; or an [OpsSlot.key].
  final String? slot;

  /// Null = all areas.
  final String? area;
  final CareFilter care;

  /// "Hide test" chip: leave test orders out of the list.
  final bool hideTest;

  const OpsListFilter({this.slot, this.area, this.care = CareFilter.all, this.hideTest = false});

  bool get isActive => slot != null || area != null || care != CareFilter.all || hideTest;

  OpsListFilter copyWith({
    String? Function()? slot,
    String? Function()? area,
    CareFilter? care,
    bool? hideTest,
  }) =>
      OpsListFilter(
        slot: slot == null ? this.slot : slot(),
        area: area == null ? this.area : area(),
        care: care ?? this.care,
        hideTest: hideTest ?? this.hideTest,
      );

  @override
  bool operator ==(Object other) =>
      other is OpsListFilter &&
      other.slot == slot &&
      other.area == area &&
      other.care == care &&
      other.hideTest == hideTest;

  @override
  int get hashCode => Object.hash(slot, area, care, hideTest);
}

bool careMatches(CareKind k, CareFilter f) => switch (f) {
      CareFilter.all => true,
      CareFilter.premium => k == CareKind.premium,
      CareFilter.express => k == CareKind.express,
      CareFilter.premiumOrExpress => k != CareKind.regular,
    };

/// The slot running now and the next one today, from [slots]. When no slot
/// is running, `now` is null and `next` is the first one still to start.
({OpsSlot? now, OpsSlot? next}) nowAndNextSlot(
  Iterable<OpsSlot> slots,
  DateTime now,
) {
  final minute = now.hour * 60 + now.minute;
  final today = <String, OpsSlot>{};
  for (final s in slots) {
    if (s.isOn(now)) today.putIfAbsent('${s.startMin}-${s.endMin}', () => s);
  }
  final sorted = today.values.toList()
    ..sort((a, b) => a.startMin != b.startMin
        ? a.startMin.compareTo(b.startMin)
        : a.endMin.compareTo(b.endMin));
  OpsSlot? current;
  for (final s in sorted) {
    if (s.startMin <= minute && minute < s.endMin) {
      current = s;
      break;
    }
  }
  // Next = first slot starting after the running one (or after now).
  final after = current?.startMin ?? minute;
  OpsSlot? next;
  for (final s in sorted) {
    if (s.startMin > after) {
      next = s;
      break;
    }
  }
  return (now: current, next: next);
}

bool _sameTodaySlot(OpsSlot a, OpsSlot? b, DateTime now) =>
    b != null &&
    a.isOn(now) &&
    a.startMin == b.startMin &&
    a.endMin == b.endMin;

/// Does [slot] pass the slot filter [key]?
bool slotMatches(
  OpsSlot? slot,
  String? key,
  DateTime now, {
  ({OpsSlot? now, OpsSlot? next})? nowNext,
}) {
  if (key == null) return true;
  if (slot == null) return false;
  if (key == kNowNextSlot) {
    final nn = nowNext;
    if (nn == null) return false;
    return _sameTodaySlot(slot, nn.now, now) ||
        _sameTodaySlot(slot, nn.next, now);
  }
  return slot.key == key;
}

/// Rows of [items] that pass [filter].
List<T> applyOpsFilter<T>(
  List<T> items,
  OpsTags Function(T) tagsOf,
  OpsListFilter filter,
  DateTime now,
) {
  if (!filter.isActive) return List<T>.of(items);
  final nn = filter.slot == kNowNextSlot
      ? nowAndNextSlot(items.map(tagsOf).map((t) => t.slot).whereType<OpsSlot>(), now)
      : null;
  return [
    for (final i in items)
      if (_passes(tagsOf(i), filter, now, nn)) i,
  ];
}

bool _passes(
  OpsTags t,
  OpsListFilter f,
  DateTime now,
  ({OpsSlot? now, OpsSlot? next})? nn, {
  bool skipSlot = false,
  bool skipArea = false,
  bool skipCare = false,
}) {
  if (!skipCare && !careMatches(t.care, f.care)) return false;
  if (!skipArea && f.area != null && t.area != f.area) return false;
  if (!skipSlot && !slotMatches(t.slot, f.slot, now, nowNext: nn)) return false;
  return true;
}

/// One filter chip: value (null = All), label and count.
class FilterOption {
  final String? value;
  final String label;
  final int count;
  const FilterOption(this.value, this.label, this.count);

  @override
  String toString() => '$label ($count)';
}

/// Chips for each group. Counts for one group apply the OTHER groups'
/// current choices, so they always add up to what you'd see on tapping.
class OpsFilterOptions {
  final List<FilterOption> slots;
  final List<FilterOption> areas;
  final List<FilterOption> care;
  const OpsFilterOptions(this.slots, this.areas, this.care);
}

OpsFilterOptions buildOpsFilterOptions<T>(
  List<T> items,
  OpsTags Function(T) tagsOf,
  OpsListFilter filter,
  DateTime now, {
  CareFilter premiumChip = CareFilter.premium,
}) {
  final tags = items.map(tagsOf).toList();
  final nn = nowAndNextSlot(tags.map((t) => t.slot).whereType<OpsSlot>(), now);

  // SLOT
  final forSlots = [
    for (final t in tags)
      if (_passes(t, filter, now, nn, skipSlot: true)) t,
  ];
  final slotCounts = <String, int>{};
  final slotByKey = <String, OpsSlot>{};
  for (final t in forSlots) {
    final s = t.slot;
    if (s == null) continue;
    slotCounts[s.key] = (slotCounts[s.key] ?? 0) + 1;
    slotByKey[s.key] = s;
  }
  // Keep a selected slot visible even when nothing matches it any more.
  for (final t in tags) {
    final s = t.slot;
    if (s != null && s.key == filter.slot) slotByKey.putIfAbsent(s.key, () => s);
  }
  final orderedSlots = slotByKey.values.toList()
    ..sort((a, b) => a.startAt(now).compareTo(b.startAt(now)));
  final nowNextCount = forSlots
      .where((t) => slotMatches(t.slot, kNowNextSlot, now, nowNext: nn))
      .length;
  final slots = <FilterOption>[
    FilterOption(null, 'All', forSlots.length),
    if (nn.now != null || nn.next != null)
      FilterOption(kNowNextSlot, 'Now + next slot', nowNextCount),
    for (final s in orderedSlots)
      FilterOption(s.key, s.label(now), slotCounts[s.key] ?? 0),
  ];

  // AREA
  final forAreas = [
    for (final t in tags)
      if (_passes(t, filter, now, nn, skipArea: true)) t,
  ];
  final areaCounts = <String, int>{};
  for (final t in forAreas) {
    final a = t.area;
    if (a == null) continue;
    areaCounts[a] = (areaCounts[a] ?? 0) + 1;
  }
  if (filter.area != null) areaCounts.putIfAbsent(filter.area!, () => 0);
  final areaNames = areaCounts.keys.toList()
    ..sort((a, b) {
      final byCount = areaCounts[b]!.compareTo(areaCounts[a]!);
      return byCount != 0 ? byCount : a.compareTo(b);
    });
  final areas = <FilterOption>[
    FilterOption(null, 'All', forAreas.length),
    for (final a in areaNames) FilterOption(a, a, areaCounts[a]!),
  ];

  // CARE
  final forCare = [
    for (final t in tags)
      if (_passes(t, filter, now, nn, skipCare: true)) t,
  ];
  final care = <FilterOption>[
    FilterOption(null, 'All', forCare.length),
    FilterOption(
      premiumChip.name,
      'Premium',
      forCare.where((t) => careMatches(t.care, premiumChip)).length,
    ),
    FilterOption(
      CareFilter.express.name,
      'Express',
      forCare.where((t) => t.care == CareKind.express).length,
    ),
  ];

  return OpsFilterOptions(slots, areas, care);
}

// ── Sort ────────────────────────────────────────────────────────────────────

/// Express first, then Premium, then by slot start (no slot last), then
/// [then] (the list's existing order), then original position. Stable.
List<T> sortOps<T>(
  List<T> items,
  OpsTags Function(T) tagsOf,
  DateTime now, {
  int Function(T a, T b)? then,
}) {
  final indexed = [for (var i = 0; i < items.length; i++) (i, items[i], tagsOf(items[i]))];
  indexed.sort((a, b) {
    final byCare = careKindRank(a.$3.care).compareTo(careKindRank(b.$3.care));
    if (byCare != 0) return byCare;
    final sa = a.$3.slot, sb = b.$3.slot;
    if (sa != null || sb != null) {
      if (sa == null) return 1;
      if (sb == null) return -1;
      final bySlot = sa.startAt(now).compareTo(sb.startAt(now));
      if (bySlot != 0) return bySlot;
    }
    if (then != null) {
      final byThen = then(a.$2, b.$2);
      if (byThen != 0) return byThen;
    }
    return a.$1.compareTo(b.$1);
  });
  return [for (final e in indexed) e.$2];
}

// ── Slot groups (rider list) ────────────────────────────────────────────────

enum SlotGroupKind { late, now, next, later, noSlot }

class SlotGroup<T> {
  final SlotGroupKind kind;
  final OpsSlot? slot;
  final List<T> items;
  final String title;
  const SlotGroup(this.kind, this.slot, this.items, this.title);
}

String _jobs(int n) => n == 1 ? '1 JOB' : '$n JOBS';

/// Groups rows under slot headings, in this order:
///   past slots ("8–10 AM · LATE · 2 JOBS"), the running slot
///   ("2–4 PM · NOW · 4 JOBS"), the next one ("4–6 PM · NEXT · 3 JOBS"),
///   everything after that ("LATER · 5 JOBS") and rows without a slot
///   ("NO SLOT · 1 JOB"). Rows keep their order inside a group.
List<SlotGroup<T>> groupBySlot<T>(
  List<T> items,
  OpsTags Function(T) tagsOf,
  DateTime now,
) {
  final nn = nowAndNextSlot(
    items.map(tagsOf).map((t) => t.slot).whereType<OpsSlot>(),
    now,
  );
  final late = <String, (OpsSlot, List<T>)>{};
  final nowItems = <T>[], nextItems = <T>[], later = <T>[], none = <T>[];
  for (final i in items) {
    final s = tagsOf(i).slot;
    if (s == null) {
      none.add(i);
    } else if (_sameTodaySlot(s, nn.now, now)) {
      nowItems.add(i);
    } else if (_sameTodaySlot(s, nn.next, now)) {
      nextItems.add(i);
    } else if (!s.endAt(now).isAfter(now)) {
      // Slot already over (earlier today or a past day).
      late.putIfAbsent(s.key, () => (s, <T>[])).$2.add(i);
    } else {
      later.add(i);
    }
  }
  final lateGroups = late.values.toList()
    ..sort((a, b) => a.$1.startAt(now).compareTo(b.$1.startAt(now)));
  return [
    for (final g in lateGroups)
      SlotGroup(SlotGroupKind.late, g.$1, g.$2,
          '${g.$1.label(now)} · LATE · ${_jobs(g.$2.length)}'),
    if (nowItems.isNotEmpty)
      SlotGroup(SlotGroupKind.now, nn.now, nowItems,
          '${nn.now!.timeLabel} · NOW · ${_jobs(nowItems.length)}'),
    if (nextItems.isNotEmpty)
      SlotGroup(SlotGroupKind.next, nn.next, nextItems,
          '${nn.next!.timeLabel} · NEXT · ${_jobs(nextItems.length)}'),
    if (later.isNotEmpty)
      SlotGroup(SlotGroupKind.later, null, later, 'LATER · ${_jobs(later.length)}'),
    if (none.isNotEmpty)
      SlotGroup(SlotGroupKind.noSlot, null, none, 'NO SLOT · ${_jobs(none.length)}'),
  ];
}
