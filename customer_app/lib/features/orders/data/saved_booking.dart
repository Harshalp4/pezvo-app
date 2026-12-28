import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../domain/models/address_model.dart';
import '../domain/models/slot_model.dart';

/// What a guest (or a customer who left before confirming) had chosen for a
/// booking, kept on the device so logging in, the app closing or a web reload
/// doesn't lose it. The items themselves (services, counts, care levels) are
/// already kept by the order draft ([CreateOrderFlowNotifier]); this adds the
/// rest of the booking and where the customer was heading.
///
/// Only what's needed to finish the booking: no payment details.
class SavedBooking {
  static const version = 1;

  final DateTime savedAt;
  final SlotModel? slot;
  final bool urgent;
  final bool express;
  final AddressModel? address;
  final String? couponCode;
  final bool termsAccepted;

  /// The booking step to open after login (e.g. /order/summary).
  final String? next;

  const SavedBooking({
    required this.savedAt,
    this.slot,
    this.urgent = false,
    this.express = false,
    this.address,
    this.couponCode,
    this.termsAccepted = false,
    this.next,
  });

  Map<String, dynamic> toJson() => {
    'v': version,
    'savedAt': savedAt.toUtc().toIso8601String(),
    if (slot != null)
      'slot': {
        'id': slot!.id,
        'date': slot!.date,
        'startTime': slot!.startTime,
        'endTime': slot!.endTime,
        if (slot!.isGoldenHour) 'isGoldenHour': true,
        if (slot!.goldenHourRupees > 0)
          'goldenHourRupees': slot!.goldenHourRupees,
      },
    'urgent': urgent,
    'express': express,
    if (address != null) 'address': address!.toJson(),
    if (couponCode != null) 'coupon': couponCode,
    'terms': termsAccepted,
    if (next != null) 'next': next,
  };

  /// Null when [raw] isn't a booking this build understands.
  static SavedBooking? tryParse(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final j = jsonDecode(raw);
      if (j is! Map<String, dynamic> || j['v'] != version) return null;
      final savedAt = DateTime.tryParse(j['savedAt'] as String? ?? '');
      if (savedAt == null) return null;
      SlotModel? slot;
      final s = j['slot'];
      if (s is Map<String, dynamic>) {
        final id = s['id'] as String? ?? '';
        final date = s['date'] as String? ?? '';
        if (id.isNotEmpty && date.isNotEmpty) {
          slot = SlotModel(
            id: id,
            date: date,
            startTime: s['startTime'] as String? ?? '',
            endTime: s['endTime'] as String? ?? '',
            available: true,
            isGoldenHour: s['isGoldenHour'] as bool? ?? false,
            goldenHourRupees: (s['goldenHourRupees'] as num?)?.toInt() ?? 0,
          );
        }
      }
      AddressModel? address;
      final a = j['address'];
      if (a is Map<String, dynamic>) {
        final parsed = AddressModel.fromJson(a);
        if (parsed.id.isNotEmpty) address = parsed;
      }
      final next = j['next'] as String?;
      return SavedBooking(
        savedAt: savedAt,
        slot: slot,
        urgent: j['urgent'] as bool? ?? false,
        express: j['express'] as bool? ?? false,
        address: address,
        couponCode: j['coupon'] as String?,
        termsAccepted: j['terms'] as bool? ?? false,
        // Only booking steps; never send someone somewhere unexpected.
        next: next != null && next.startsWith('/order/') ? next : null,
      );
    } catch (_) {
      return null;
    }
  }
}

/// Reads and writes [SavedBooking] in shared preferences (localStorage on
/// the web). Kept for [ttl] after the last change.
class SavedBookingStore {
  SavedBookingStore._();

  static const key = 'saved_booking_v1';
  static const ttl = Duration(days: 7);

  // The order draft's own keys (see create_order_provider.dart), cleared
  // with an expired booking so its items go too.
  static const draftKeys = [
    'order_draft_services',
    'order_draft_garment_counts',
    'order_draft_care_levels',
  ];

  /// The saved booking, or null when there is none, it's unreadable, or it
  /// is older than [ttl]. An unreadable or expired booking is removed (an
  /// expired one together with its items).
  static Future<SavedBooking?> load({DateTime? now}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(key);
      if (raw == null) return null;
      final b = SavedBooking.tryParse(raw);
      if (b == null) {
        await prefs.remove(key);
        return null;
      }
      if ((now ?? DateTime.now()).difference(b.savedAt) > ttl) {
        await prefs.remove(key);
        for (final k in draftKeys) {
          await prefs.remove(k);
        }
        return null;
      }
      return b;
    } catch (_) {
      return null;
    }
  }

  static Future<void> save(SavedBooking booking) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(key, jsonEncode(booking.toJson()));
    } catch (_) {}
  }

  static Future<void> clear() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(key);
    } catch (_) {}
  }
}
