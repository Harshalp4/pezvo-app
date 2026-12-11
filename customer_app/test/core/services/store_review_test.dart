import 'package:flutter_test/flutter_test.dart';
import 'package:pezvo_app/core/services/store_review.dart';

void main() {
  final now = DateTime(2026, 12, 11);
  test('never asks on the first delivered order', () {
    expect(StoreReview.shouldAsk(deliveredCount: 1, lastAsked: null, now: now), isFalse);
  });
  test('asks from the second delivered order', () {
    expect(StoreReview.shouldAsk(deliveredCount: 2, lastAsked: null, now: now), isTrue);
  });
  test('waits 120 days between asks', () {
    expect(StoreReview.shouldAsk(deliveredCount: 5, lastAsked: now.subtract(const Duration(days: 30)), now: now), isFalse);
    expect(StoreReview.shouldAsk(deliveredCount: 5, lastAsked: now.subtract(const Duration(days: 121)), now: now), isTrue);
  });
}
