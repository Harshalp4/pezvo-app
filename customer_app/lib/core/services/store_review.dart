import 'package:flutter/foundation.dart';
import 'package:in_app_review/in_app_review.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Asks for an App Store / Play Store rating at a happy moment: when the
/// customer opens a delivered order, from their second delivered order on,
/// and at most once every 120 days. The OS decides whether the card actually
/// shows (Apple caps it at 3 times a year), and the customer rates without
/// leaving the app. No question is asked first, as both stores require.
class StoreReview {
  StoreReview._();

  static const _seenKey = 'store_review_delivered_orders';
  static const _askedKey = 'store_review_last_asked_ms';
  static const minDeliveredOrders = 2;
  static const gap = Duration(days: 120);

  static Future<void> onDeliveredOrderViewed(String orderId) async {
    if (kIsWeb) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final seen = prefs.getStringList(_seenKey) ?? <String>[];
      if (!seen.contains(orderId)) {
        seen.add(orderId);
        // Only the count matters; keep the list short.
        await prefs.setStringList(
          _seenKey,
          seen.length > 20 ? seen.sublist(seen.length - 20) : seen,
        );
      }
      if (!shouldAsk(
        deliveredCount: seen.length,
        lastAsked: _readTime(prefs.getInt(_askedKey)),
        now: DateTime.now(),
      )) {
        return;
      }
      final review = InAppReview.instance;
      if (!await review.isAvailable()) return;
      await prefs.setInt(_askedKey, DateTime.now().millisecondsSinceEpoch);
      await review.requestReview();
    } catch (_) {
      // A rating prompt is never worth an error on screen.
    }
  }

  @visibleForTesting
  static bool shouldAsk({
    required int deliveredCount,
    required DateTime? lastAsked,
    required DateTime now,
  }) {
    if (deliveredCount < minDeliveredOrders) return false;
    return lastAsked == null || now.difference(lastAsked) >= gap;
  }

  static DateTime? _readTime(int? ms) =>
      ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
}
