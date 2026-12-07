import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'models/operator_order.dart';

/// How loud an alert is. Drives colour, sort order and whether it counts on
/// the bell badge.
enum AlertLevel { critical, warning, info }

/// One thing on the bell: either worked out live from the current orders
/// (overdue, starting soon, urgent waiting…) or a push we received.
class OpsAlert {
  final String id; // stable: kind + orderId
  final AlertLevel level;
  final String title;
  final String body;
  final String? orderId;
  final String? orderNumber;
  final DateTime time;

  const OpsAlert({
    required this.id,
    required this.level,
    required this.title,
    required this.body,
    this.orderId,
    this.orderNumber,
    required this.time,
  });
}

String _mins(Duration d) {
  final m = d.inMinutes.abs();
  if (m < 60) return '$m min';
  final h = m ~/ 60, r = m % 60;
  return r == 0 ? '$h h' : '$h h $r min';
}

/// Alerts that are true right now for these orders. Recomputed on every
/// refresh, so they disappear by themselves once the job moves on.
List<OpsAlert> liveAlerts(List<OperatorOrder> orders, {DateTime? now}) {
  final t = now ?? DateTime.now();
  final out = <OpsAlert>[];
  for (final o in orders) {
    final who = o.customerName.trim().isEmpty
        ? 'Customer'
        : o.customerName.trim();
    final where = _area(o);
    final tail = [who, if (where != null) where].join(' · ');

    if (o.step == OperatorStep.startPickup && o.isUrgent) {
      out.add(
        OpsAlert(
          id: 'urgent:${o.orderId}',
          level: AlertLevel.critical,
          title: 'Urgent pickup waiting · #${o.orderNumber}',
          body: '$tail. Nobody has taken it yet.',
          orderId: o.orderId,
          orderNumber: o.orderNumber,
          time: o.bookedAt ?? t,
        ),
      );
      continue;
    }
    if (o.isPickupOverdue) {
      out.add(
        OpsAlert(
          id: 'overdue:${o.orderId}',
          level: AlertLevel.critical,
          title:
              'Pickup overdue by ${_mins(t.difference(o.pickupTo!))} · #${o.orderNumber}',
          body: '$tail. Call the customer and update the time.',
          orderId: o.orderId,
          orderNumber: o.orderNumber,
          time: o.pickupTo!,
        ),
      );
      continue;
    }
    if (o.isPickupStage && o.pickupFrom != null) {
      final until = o.pickupFrom!.difference(t);
      if (until.inMinutes <= 30 && until.inMinutes > 0) {
        out.add(
          OpsAlert(
            id: 'soon:${o.orderId}',
            level: AlertLevel.warning,
            title: 'Pickup in ${_mins(until)} · #${o.orderNumber}',
            body: '$tail. Leave now to reach on time.',
            orderId: o.orderId,
            orderNumber: o.orderNumber,
            time: o.pickupFrom!,
          ),
        );
        continue;
      }
      if (until.inMinutes <= 0 &&
          o.pickupTo != null &&
          o.pickupTo!.isAfter(t)) {
        out.add(
          OpsAlert(
            id: 'window:${o.orderId}',
            level: AlertLevel.warning,
            title: 'Pickup window open now · #${o.orderNumber}',
            body: '$tail. Window ends in ${_mins(o.pickupTo!.difference(t))}.',
            orderId: o.orderId,
            orderNumber: o.orderNumber,
            time: o.pickupFrom!,
          ),
        );
        continue;
      }
    }
    if (o.step == OperatorStep.startPickup) {
      out.add(
        OpsAlert(
          id: 'new:${o.orderId}',
          level: AlertLevel.info,
          title: 'New pickup to accept · #${o.orderNumber}',
          body: tail,
          orderId: o.orderId,
          orderNumber: o.orderNumber,
          time: o.bookedAt ?? t,
        ),
      );
      continue;
    }
    if (o.isPickupStage && o.pickupFrom == null && !o.isUrgent) {
      out.add(
        OpsAlert(
          id: 'noslot:${o.orderId}',
          level: AlertLevel.warning,
          title: 'No pickup time · #${o.orderNumber}',
          body: '$tail. Call to fix a time.',
          orderId: o.orderId,
          orderNumber: o.orderNumber,
          time: o.bookedAt ?? t,
        ),
      );
      continue;
    }
    if (o.step == OperatorStep.takeForDelivery) {
      out.add(
        OpsAlert(
          id: 'ready:${o.orderId}',
          level: AlertLevel.info,
          title: 'Ready to deliver · #${o.orderNumber}',
          body: '$tail${o.isExpressDelivery ? ' · EXPRESS' : ''}',
          orderId: o.orderId,
          orderNumber: o.orderNumber,
          time: o.updatedAt ?? t,
        ),
      );
    }
  }
  out.sort((a, b) {
    final l = a.level.index - b.level.index;
    return l != 0 ? l : a.time.compareTo(b.time);
  });
  return out;
}

/// Pincode (and locality when we can tell) for area filters and alert text.
String? pincodeOf(OperatorOrder o) {
  final m = RegExp(r'\b(\d{6})\b').firstMatch(o.addressLine ?? '');
  return m?.group(1);
}

String? _area(OperatorOrder o) {
  final parts = (o.addressLine ?? '').split(',').map((s) => s.trim()).toList();
  // "…, Sector 19, Nerul, Navi Mumbai, 400706" → "Nerul"
  if (parts.length >= 3) {
    final i = parts.length - 3;
    if (i >= 0 && parts[i].isNotEmpty && !RegExp(r'^\d').hasMatch(parts[i])) {
      return parts[i];
    }
  }
  return pincodeOf(o);
}

/// Pushes we received (new jobs etc.), kept on the phone so the bell still
/// shows them after the app restarts. Newest first, at most 50.
class AlertInbox {
  static const _key = 'ops_alert_inbox_v1';
  static const _seenKey = 'ops_alert_seen_v1';
  static const _firedKey = 'ops_alert_fired_v1';

  final List<OpsAlert> items;
  final Set<String> readIds;
  const AlertInbox(this.items, this.readIds);

  static Future<AlertInbox> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getStringList(_key) ?? const [];
      final items = raw.map((s) {
        final m = jsonDecode(s) as Map<String, dynamic>;
        return OpsAlert(
          id: m['id'] as String,
          level: AlertLevel.values[(m['level'] as num?)?.toInt() ?? 2],
          title: m['title'] as String? ?? '',
          body: m['body'] as String? ?? '',
          orderId: m['orderId'] as String?,
          orderNumber: m['orderNumber'] as String?,
          time: DateTime.tryParse(m['time'] as String? ?? '') ?? DateTime.now(),
        );
      }).toList();
      return AlertInbox(items, (p.getStringList(_seenKey) ?? const []).toSet());
    } catch (_) {
      return const AlertInbox([], {});
    }
  }

  static Future<void> add(OpsAlert a) async {
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getStringList(_key) ?? <String>[];
      raw.insert(
        0,
        jsonEncode({
          'id': a.id,
          'level': a.level.index,
          'title': a.title,
          'body': a.body,
          'orderId': a.orderId,
          'orderNumber': a.orderNumber,
          'time': a.time.toIso8601String(),
        }),
      );
      await p.setStringList(_key, raw.take(50).toList());
    } catch (_) {}
  }

  /// Marks every alert id given as read (used when the bell is opened).
  static Future<void> markRead(Iterable<String> ids) async {
    try {
      final p = await SharedPreferences.getInstance();
      final seen = (p.getStringList(_seenKey) ?? <String>[]).toSet()
        ..addAll(ids);
      // Keep the list from growing forever.
      final trimmed = seen.toList();
      await p.setStringList(
        _seenKey,
        trimmed.length > 400 ? trimmed.sublist(trimmed.length - 400) : trimmed,
      );
    } catch (_) {}
  }

  static Future<void> clear() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.remove(_key);
    } catch (_) {}
  }

  /// True the first time an alert id is seen, so a phone notification for
  /// "pickup in 15 min" or "overdue" fires once, not on every refresh.
  static Future<bool> firstTime(String id) async {
    try {
      final p = await SharedPreferences.getInstance();
      final fired = (p.getStringList(_firedKey) ?? <String>[]);
      if (fired.contains(id)) return false;
      fired.add(id);
      await p.setStringList(
        _firedKey,
        fired.length > 400 ? fired.sublist(fired.length - 400) : fired,
      );
      return true;
    } catch (_) {
      return false;
    }
  }
}
