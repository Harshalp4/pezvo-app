import 'package:flutter_test/flutter_test.dart';
import 'package:pezvo_app/core/utils/slot_format.dart';
import 'package:pezvo_app/features/home/presentation/providers/care_preferences_provider.dart';

void main() {
  final now = DateTime(2026, 12, 1, 15, 0); // Tue 1 Dec

  test('time ranges read like people say them', () {
    expect(friendlyTimeRange('16:00:00', '18:00:00'), '4–6 PM');
    expect(friendlyTimeRange('11:00', '13:00'), '11 AM–1 PM');
    expect(friendlyTimeRange('10:30', '11:30'), '10:30–11:30 AM');
    expect(friendlyTimeRange('06:00 PM', '08:00 PM'), '6–8 PM');
    expect(friendlyTimeRange('soon', '18:00'), isNull);
  });

  test('days are relative when close, dated otherwise', () {
    expect(friendlyDay(DateTime(2026, 12, 1), now: now), 'Today');
    expect(friendlyDay(DateTime(2026, 12, 2), now: now), 'Tomorrow');
    expect(friendlyDay(DateTime(2026, 11, 30), now: now), 'Yesterday');
    expect(friendlyDay(DateTime(2026, 12, 5), now: now), 'Sat 5 Dec');
  });

  test('full slot and the order-list server string', () {
    expect(
      friendlySlot('2026-12-01', '16:00:00', '18:00:00', now: now),
      'Today · 4–6 PM',
    );
    expect(
      friendlySlotDisplay('2026-12-06 08:00-10:00', now: now),
      'Sun 6 Dec · 8–10 AM',
    );
    expect(friendlySlotDisplay('ASAP', now: now), 'ASAP');
  });

  test('sending line is added once and replaced, never duplicated', () {
    final first = mergeSendingInstructions('Care requests: Gentle wash', [
      'Dry Clean',
      'Home Linen',
    ]);
    expect(first, 'Sending: Dry Clean, Home Linen\nCare requests: Gentle wash');
    final again = mergeSendingInstructions(first, ['Shoe Cleaning']);
    expect(again, 'Sending: Shoe Cleaning\nCare requests: Gentle wash');
    expect(
      mergeSendingInstructions(again, const []),
      'Care requests: Gentle wash',
    );
  });
}
