import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pezvo_operations/core/services/alarm_check_reminder.dart';
import 'package:pezvo_operations/core/services/app_update_gate.dart';
import 'package:pezvo_operations/core/services/local_notifications_service.dart';
import 'package:pezvo_operations/core/services/staff_alert_routing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('force update', () {
    test('blocks only when older than the minimum', () {
      expect(needsForceUpdate(currentBuild: 6, minBuild: 7), isTrue);
      expect(needsForceUpdate(currentBuild: 7, minBuild: 7), isFalse);
      expect(needsForceUpdate(currentBuild: 9, minBuild: 7), isFalse);
    });

    test('never blocks when the build or the minimum is unknown / off', () {
      expect(needsForceUpdate(currentBuild: 0, minBuild: 7), isFalse);
      expect(needsForceUpdate(currentBuild: 6, minBuild: 0), isFalse);
    });

    test('reads the minimum tolerantly and takes the higher key', () {
      expect(opsMinBuild({}), 0);
      expect(opsMinBuild({'ops_min_supported_build': ' 8 '}), 8);
      expect(opsMinBuild({'ops_min_supported_build': 'abc'}), 0);
      expect(opsMinBuild({'ops_min_supported_build': '5', 'ops_min_build': '9'}), 9);
    });

    test('update text names the version to ask for', () {
      expect(opsUpdateRequiredText(9), contains('version 9'));
      expect(opsUpdateRequiredText(0), contains('new version'));
    });
  });

  group('daily alarm check', () {
    test('day key is the local calendar date', () {
      expect(AlarmCheckReminder.dayKey(DateTime(2026, 3, 4, 23, 59)), '2026-03-04');
    });

    test('shows on the first open of a new day only', () {
      final now = DateTime(2026, 12, 20, 9);
      expect(AlarmCheckReminder.shouldShow(lastDoneDay: null, now: now), isTrue);
      expect(AlarmCheckReminder.shouldShow(lastDoneDay: '2026-12-19', now: now), isTrue);
      expect(AlarmCheckReminder.shouldShow(lastDoneDay: '2026-12-20', now: now), isFalse);
    });

    test('Done hides it for today and it comes back tomorrow', () async {
      SharedPreferences.setMockInitialValues({});
      var now = DateTime(2026, 12, 20, 9);
      final n = AlarmCheckReminderNotifier(clock: () => now);
      await n.refresh();
      expect(n.state, isTrue);
      await n.markDone();
      expect(n.state, isFalse);
      await n.refresh();
      expect(n.state, isFalse);
      now = DateTime(2026, 12, 21, 8);
      await n.refresh();
      expect(n.state, isTrue);
      n.dispose();
    });

    test('provider starts hidden then reads storage', () async {
      SharedPreferences.setMockInitialValues({AlarmCheckReminder.prefsKey: AlarmCheckReminder.dayKey(DateTime.now())});
      final c = ProviderContainer();
      addTearDown(c.dispose);
      expect(c.read(alarmCheckReminderProvider), isFalse);
      await Future<void>.delayed(Duration.zero);
      expect(c.read(alarmCheckReminderProvider), isFalse);
    });
  });

  group('staff alerts', () {
    test('background handler draws job, pickup and staff alerts only', () {
      for (final t in ['NewJob', 'pickup_reminder', 'pickup_escalation', 'pickup_no_accept', 'garment_missing', '']) {
        expect(StaffAlertRouting.isOurPushType(t), isTrue, reason: t);
      }
      expect(StaffAlertRouting.isOurPushType('chat'), isFalse);
    });

    test('a missing-garment alert opens the order for shop roles', () {
      expect(StaffAlertRouting.opensOrder('garment_missing'), isTrue);
      expect(StaffAlertRouting.opensOrder('pickup_no_accept'), isFalse);
      expect(StaffAlertRouting.routeFor(orderId: 'abc', role: 'Operator', home: '/h'), '/facility/order/abc');
      expect(StaffAlertRouting.routeFor(orderId: 'abc', role: 'FacilityStaff', home: '/h'), '/facility/order/abc');
      expect(StaffAlertRouting.routeFor(orderId: 'abc', role: 'Admin', home: '/h'), '/h');
      expect(StaffAlertRouting.routeFor(orderId: null, role: 'Operator', home: '/h'), '/h');
    });

    test('payload keeps the alert kind', () {
      final p = LocalNotificationsService.encodePayload(urgent: true, orderId: 'x', kind: 'garment_missing');
      expect(LocalNotificationsService.payloadKind(p), 'garment_missing');
      expect(LocalNotificationsService.payloadKind('not json'), isNull);
      expect(LocalNotificationsService.payloadKind(null), isNull);
    });
  });
}
