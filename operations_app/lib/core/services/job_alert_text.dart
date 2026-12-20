/// Alarm wording for the ops app, same as the server's JobAlertText
/// (api/Application/Services/JobAlertText.cs). Used for in-app (SignalR)
/// alerts and when an older server sends a push without the new lines.
///
/// Every alarm says what, where and when:
///   title: "★ PREMIUM pickup · PZV-20261220-0010"
///   body:  "Priya, Thakurli · Today 2–4 PM"          ← shown when collapsed
///          "5 items · Dry clean, Ironing · ₹1,250"
///          "B-402, Sai Krupa, Dombivli"
class JobAlertText {
  JobAlertText._();

  static String? _blank(Object? v) {
    final s = v?.toString().trim() ?? '';
    return s.isEmpty ? null : s;
  }

  /// First word of a name; null when blank.
  static String? firstName(Object? name) {
    final n = _blank(name);
    if (n == null) return null;
    final first = n.split(RegExp(r'\s+')).first;
    return first.length > 20 ? first.substring(0, 20) : first;
  }

  /// "★ PREMIUM pickup · PZV-1", "⚡ EXPRESS pickup · URGENT · PZV-1",
  /// "⚡ URGENT pickup · PZV-1", "New pickup · PZV-1".
  static String title({required bool urgent, String? careKind, String? orderNumber}) {
    final care = careKind?.trim().toLowerCase();
    var kind = switch (care) {
      'express' => '⚡ EXPRESS pickup',
      'premium' => '★ PREMIUM pickup',
      _ => urgent ? '⚡ URGENT pickup' : 'New pickup',
    };
    if (urgent && (care == 'express' || care == 'premium')) kind += ' · URGENT';
    final no = _blank(orderNumber);
    return no == null ? kind : '$kind · $no';
  }

  /// One fact per line; missing facts are skipped; never empty.
  static String body({
    required bool urgent,
    String? customerFirstName,
    String? area,
    String? slotLabel,
    int? itemCount,
    String? serviceSummary,
    String? amount,
    String? address,
  }) {
    final name = firstName(customerFirstName);
    final place = _blank(area);
    final who = name != null && place != null ? '$name, $place' : (name ?? place ?? 'New customer');
    final slot = _blank(slotLabel) ?? (urgent ? 'As soon as possible' : null);
    final lines = <String>[slot != null ? '$who · $slot' : who];

    final what = <String>[
      if ((itemCount ?? 0) > 0) '$itemCount ${itemCount == 1 ? 'item' : 'items'}',
      if (_blank(serviceSummary) != null) _blank(serviceSummary)!,
      if (_blank(amount) != null) _blank(amount)!,
    ];
    if (what.isNotEmpty) lines.add(what.join(' · '));

    final addr = _blank(address);
    if (addr != null && addr.toLowerCase() != place?.toLowerCase()) {
      lines.add(addr.length > 80 ? '${addr.substring(0, 80)}…' : addr);
    }
    return lines.join('\n');
  }

  /// Body built from a push / SignalR data map (string or typed values).
  static String bodyFromData(Map<String, dynamic> d) => body(
        urgent: d['urgent'] == true || d['urgent'] == 'true',
        customerFirstName: d['customerFirstName']?.toString(),
        area: d['area']?.toString(),
        slotLabel: d['slotLabel']?.toString(),
        itemCount: int.tryParse(d['itemCount']?.toString() ?? ''),
        serviceSummary: d['serviceSummary']?.toString(),
        amount: d['amount']?.toString(),
        address: d['address']?.toString(),
      );

  /// Does this alert count as urgent for quiet hours (rings anyway when the
  /// shop allows)? New jobs: urgent or Express. Staff alerts: the server's
  /// "urgentJob" flag (their "urgent" is always true — it's the loud channel).
  static bool urgentForQuietHours(Map<String, dynamic> d) {
    final type = (d['type'] ?? d['kind'] ?? '').toString().toLowerCase();
    bool t(Object? v) => v == true || v == 'true';
    if (type == 'garment_missing' || type.startsWith('pickup_')) return t(d['urgentJob']);
    return t(d['urgent']) || d['careKind']?.toString().toLowerCase() == 'express';
  }
}
