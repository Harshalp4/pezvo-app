import 'package:flutter_test/flutter_test.dart';
import 'package:pezvo_operations/core/services/alarm_quiet_hours.dart';
import 'package:pezvo_operations/core/services/job_alert_text.dart';
import 'package:pezvo_operations/core/services/local_notifications_service.dart';
import 'package:pezvo_operations/features/rider/presentation/screens/incoming_alert_screen.dart';

DateTime at(int h, int m, {int day = 20}) => DateTime(2026, 12, day, h, m);

void main() {
  group('quiet hours range', () {
    test('overnight 22:00 → 07:00', () {
      expect(AlarmQuietHours.inRange(at(21, 59), '22:00', '07:00'), isFalse);
      expect(AlarmQuietHours.inRange(at(22, 0), '22:00', '07:00'), isTrue);
      expect(AlarmQuietHours.inRange(at(23, 59), '22:00', '07:00'), isTrue);
      expect(AlarmQuietHours.inRange(at(0, 0), '22:00', '07:00'), isTrue);
      expect(AlarmQuietHours.inRange(at(6, 59), '22:00', '07:00'), isTrue);
      expect(AlarmQuietHours.inRange(at(7, 0), '22:00', '07:00'), isFalse);
      expect(AlarmQuietHours.inRange(at(12, 0), '22:00', '07:00'), isFalse);
    });

    test('same-day 13:00 → 15:30', () {
      expect(AlarmQuietHours.inRange(at(12, 59), '13:00', '15:30'), isFalse);
      expect(AlarmQuietHours.inRange(at(13, 0), '13:00', '15:30'), isTrue);
      expect(AlarmQuietHours.inRange(at(15, 29), '13:00', '15:30'), isTrue);
      expect(AlarmQuietHours.inRange(at(15, 30), '13:00', '15:30'), isFalse);
      expect(AlarmQuietHours.inRange(at(23, 0), '13:00', '15:30'), isFalse);
    });

    test('equal or unreadable times are never quiet', () {
      expect(AlarmQuietHours.inRange(at(22, 0), '22:00', '22:00'), isFalse);
      expect(AlarmQuietHours.inRange(at(23, 0), '10pm', '07:00'), isFalse);
      expect(AlarmQuietHours.inRange(at(23, 0), '25:00', '07:00'), isFalse);
      expect(AlarmQuietHours.parseMinutes('7:05'), 425);
    });
  });

  group('ring or silent', () {
    const shopOn = ShopQuietHours(enabled: true, start: '22:00', end: '07:00');
    const shopOff = ShopQuietHours();
    const follow = DeviceQuietPrefs();

    QuietDecision d(DateTime now,
            {ShopQuietHours shop = shopOn,
            DeviceQuietPrefs device = follow,
            bool urgent = false,
            bool isTest = false}) =>
        AlarmQuietHours.decide(now: now, shop: shop, device: device, urgent: urgent, isTest: isTest);

    test('shop hours silence normal alerts, urgent still rings by default', () {
      expect(d(at(23, 0)).ring, isFalse);
      expect(d(at(23, 0)).reason, QuietReason.shopQuietHours);
      expect(d(at(23, 0), urgent: true).ring, isTrue);
      expect(d(at(23, 0), urgent: true).reason, QuietReason.urgentAllowed);
      expect(d(at(10, 0)).ring, isTrue);
      expect(d(at(23, 0), shop: shopOff).ring, isTrue);
    });

    test('shop can make urgent silent too', () {
      const strict = ShopQuietHours(enabled: true, start: '22:00', end: '07:00', allowUrgent: false);
      expect(d(at(2, 0), shop: strict, urgent: true).ring, isFalse);
    });

    test('not following the shop rings in shop hours', () {
      expect(d(at(23, 0), device: const DeviceQuietPrefs(followShop: false)).ring, isTrue);
    });

    test('own hours replace the shop hours', () {
      const own = DeviceQuietPrefs(ownEnabled: true, ownStart: '13:00', ownEnd: '14:00');
      expect(d(at(13, 30), device: own).reason, QuietReason.ownQuietHours);
      expect(d(at(23, 0), device: own).ring, isTrue); // shop hours ignored
      expect(d(at(13, 30), device: own, urgent: true).ring, isTrue);
    });

    test('silence until a time, then rings again', () {
      final dev = DeviceQuietPrefs(silencedUntil: at(11, 0));
      expect(d(at(10, 30), shop: shopOff, device: dev).reason, QuietReason.silencedManually);
      expect(d(at(11, 0), shop: shopOff, device: dev).ring, isTrue);
      expect(d(at(10, 30), shop: shopOff, device: dev, urgent: true).ring, isTrue);
    });

    test('test alarm always rings', () {
      final dev = DeviceQuietPrefs(silencedUntil: at(23, 0));
      expect(d(at(22, 30), device: dev, isTest: true).ring, isTrue);
    });

    test('next morning and active-quiet end time', () {
      expect(AlarmQuietHours.nextMorning(at(23, 0)), at(7, 0, day: 21));
      expect(AlarmQuietHours.nextMorning(at(5, 0)), at(7, 0));
      expect(AlarmQuietHours.nextMorning(at(7, 0)), at(7, 0, day: 21));
      final q = AlarmQuietHours.activeQuiet(now: at(23, 0), shop: shopOn, device: follow)!;
      expect(q.until, at(7, 0, day: 21));
      expect(AlarmQuietHours.activeQuiet(now: at(3, 0), shop: shopOn, device: follow)!.until, at(7, 0));
      expect(AlarmQuietHours.activeQuiet(now: at(12, 0), shop: shopOn, device: follow), isNull);
      expect(AlarmQuietHours.clock(at(7, 0)), '7:00 AM');
      expect(AlarmQuietHours.clockOf('22:30'), '10:30 PM');
    });

    test('shop config parsing with defaults', () {
      final s = ShopQuietHours.fromConfig({'alarm_quiet_enabled': 'true', 'alarm_quiet_start': 'bad'});
      expect(s.enabled, isTrue);
      expect(s.start, '22:00');
      expect(s.end, '07:00');
      expect(s.allowUrgent, isTrue);
      expect(ShopQuietHours.fromConfig({}).enabled, isFalse);
      expect(ShopQuietHours.fromConfig({'alarm_quiet_allow_urgent': 'false'}).allowUrgent, isFalse);
    });
  });

  group('alarm text', () {
    test('full body: who + when, what + amount, address', () {
      expect(
        JobAlertText.body(
          urgent: false,
          customerFirstName: 'Priya Shah',
          area: 'Thakurli',
          slotLabel: 'Today 2–4 PM',
          itemCount: 5,
          serviceSummary: 'Dry clean, Ironing',
          amount: '₹1,250',
          address: 'B-402, Sai Krupa, Dombivli',
        ),
        'Priya, Thakurli · Today 2–4 PM\n5 items · Dry clean, Ironing · ₹1,250\nB-402, Sai Krupa, Dombivli',
      );
    });

    test('old pushes with missing fields still read well', () {
      expect(JobAlertText.body(urgent: false), 'New customer');
      expect(JobAlertText.body(urgent: true, area: 'Thakurli', address: 'Thakurli'),
          'Thakurli · As soon as possible');
      expect(JobAlertText.bodyFromData({'urgent': 'false', 'itemCount': '1', 'area': ''}), 'New customer\n1 item');
    });

    test('urgency for quiet hours', () {
      expect(JobAlertText.urgentForQuietHours({'type': 'NewJob', 'urgent': 'true'}), isTrue);
      expect(JobAlertText.urgentForQuietHours({'type': 'NewJob', 'urgent': 'false', 'careKind': 'express'}), isTrue);
      expect(JobAlertText.urgentForQuietHours({'type': 'NewJob', 'urgent': 'false', 'careKind': 'premium'}), isFalse);
      // Staff alerts are always sent on the loud channel; only urgentJob counts.
      expect(JobAlertText.urgentForQuietHours({'type': 'garment_missing', 'urgent': 'true'}), isFalse);
      expect(JobAlertText.urgentForQuietHours({'type': 'pickup_no_accept', 'urgent': 'true', 'urgentJob': 'true'}), isTrue);
    });

    test('payload round-trips the new fields and the quiet flag', () {
      final p = LocalNotificationsService.encodePayload(
        urgent: true,
        orderId: 'o1',
        orderNumber: 'PZV-1',
        customerFirstName: 'Priya',
        slotLabel: 'Today 2–4 PM',
        serviceSummary: 'Dry clean',
        amount: '₹900',
        quiet: true,
      );
      expect(p, contains('Today 2–4 PM'));
      final args = IncomingAlertArgs.fromData({
        'orderId': 'o1',
        'urgent': true,
        'customerFirstName': 'Priya',
        'slotLabel': 'Today 2–4 PM',
        'itemCount': 3,
        'quiet': true,
      });
      expect(args.urgent, isTrue);
      expect(args.itemCount, 3);
      expect(args.slotLabel, 'Today 2–4 PM');
      expect(args.quiet, isTrue);
      expect(IncomingAlertArgs.fromData({}).quiet, isFalse);
    });
  });
}
