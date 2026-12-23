import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pezvo_operations/core/alarms/order_alarm.dart';
import 'package:pezvo_operations/core/alarms/order_alarm_widgets.dart';
import 'package:pezvo_operations/core/care/ops_list_filter.dart';
import 'package:pezvo_operations/core/network/dio_client.dart';
import 'package:pezvo_operations/features/auth/data/auth_repository.dart';
import 'package:pezvo_operations/features/auth/domain/models/auth_state.dart';
import 'package:pezvo_operations/features/auth/presentation/providers/auth_provider.dart';
import 'package:pezvo_operations/features/rider/presentation/screens/incoming_alert_screen.dart';

/// Auth fixed to a given state (no network).
class _FixedAuth extends AuthNotifier {
  _FixedAuth(Ref ref, AuthState s) : super(AuthRepository(DioClient()), ref) {
    state = s;
  }
}

Widget _host(AuthState auth, Widget child) => ProviderScope(
  key: UniqueKey(), // fresh scope per pump
  overrides: [authProvider.overrideWith((ref) => _FixedAuth(ref, auth))],
  child: MaterialApp(
    home: Scaffold(body: Center(child: child)),
  ),
);

void main() {
  group('alarm mode decision', () {
    test('push alarmMode → ring / silent / off; unknown or missing = ring', () {
      expect(orderAlarmFrom('off'), OrderAlarm.off);
      expect(orderAlarmFrom('Silent'), OrderAlarm.silent);
      expect(orderAlarmFrom('ring'), OrderAlarm.ring);
      expect(orderAlarmFrom(null), OrderAlarm.ring);
      expect(orderAlarmFrom('loud'), OrderAlarm.ring);
    });

    test('Off shows nothing, Silent is quiet, Ring is normal', () {
      expect(
        alarmPresentationFromData({'alarmMode': 'off'}),
        AlarmPresentation.none,
      );
      expect(
        alarmPresentationFromData({'alarmMode': 'silent'}),
        AlarmPresentation.quiet,
      );
      expect(
        alarmPresentationFromData({'alarmMode': 'ring'}),
        AlarmPresentation.normal,
      );
      expect(
        alarmPresentationFromData({}),
        AlarmPresentation.normal,
      ); // older server
    });

    test('the alarm self-test always rings', () {
      expect(
        alarmPresentation(alarm: OrderAlarm.off, selfTest: true),
        AlarmPresentation.normal,
      );
      expect(
        alarmPresentation(alarm: OrderAlarm.silent, selfTest: true),
        AlarmPresentation.normal,
      );
    });

    test('job list tags: own mode first, then the test-order setting', () {
      final testOrder = OrderAlarmTags.fromJson({
        'isTest': true,
        'alarmMode': 'Normal',
      });
      expect(testOrder.effective(null), OrderAlarm.silent); // default silent
      expect(testOrder.effective('off'), OrderAlarm.off);
      expect(testOrder.effective('ring'), OrderAlarm.ring);
      final real = OrderAlarmTags.fromJson({'isTest': false});
      expect(real.effective('off'), OrderAlarm.ring);
      final off = OrderAlarmTags.fromJson({
        'alarmMode': 'Off',
        'alarmChangedBy': 'Ravi',
        'alarmReason': 'testing',
      });
      expect(off.effective('ring'), OrderAlarm.off);
      expect(off.note, 'Alarm off · by Ravi · testing');
      expect(OrderAlarmTags.fromJson({'alarmMode': 'Silent'}).note, 'Silent');
      expect(real.note, isNull);
      expect(OrderAlarmTags.fromJson(null).isTest, isFalse);
    });

    test(
      'full-screen alert args: silent / off orders never start the siren',
      () {
        final silent = IncomingAlertArgs.fromData({
          'orderId': 'a',
          'alarmMode': 'silent',
          'isTest': 'true',
        });
        expect(silent.quiet, isTrue);
        expect(silent.isTestOrder, isTrue);
        expect(silent.isTest, isFalse); // not the self-test
        expect(
          IncomingAlertArgs.fromData({
            'orderId': 'a',
            'alarmMode': 'ring',
          }).quiet,
          isFalse,
        );
        expect(IncomingAlertArgs.fromData({'orderId': 'a'}).quiet, isFalse);
      },
    );

    test('"Hide test" drops test orders only when on', () {
      final items = [
        const OrderAlarmTags(isTest: true),
        const OrderAlarmTags(),
      ];
      expect(withoutTestOrders(items, (t) => t, hide: true), [items[1]]);
      expect(withoutTestOrders(items, (t) => t, hide: false), items);
      const f = OpsListFilter();
      expect(f.isActive, isFalse);
      expect(f.copyWith(hideTest: true).isActive, isTrue);
      expect(f.copyWith(hideTest: true), const OpsListFilter(hideTest: true));
    });
  });

  group('permission gating', () {
    test('hasPermission: key or wildcard', () {
      expect(
        hasPermission(['alarms.stop_order'], StaffPermissions.alarmsStopOrder),
        isTrue,
      );
      expect(hasPermission(['*'], StaffPermissions.alarmsStopOrder), isTrue);
      expect(
        hasPermission(['orders.mark_test'], StaffPermissions.alarmsStopOrder),
        isFalse,
      );
      expect(
        hasPermission(const [], StaffPermissions.alarmsStopOrder),
        isFalse,
      );
      expect(
        const AuthState(permissions: ['orders.mark_test']).canMarkTest,
        isTrue,
      );
      expect(const AuthState().canStopOrderAlarm, isFalse);
      // copyWith keeps permissions unless replaced.
      expect(
        const AuthState(
          permissions: ['*'],
        ).copyWith(userName: 'x').canStopOrderAlarm,
        isTrue,
      );
    });

    testWidgets(
      '"Stop alarm for this order" shows only with alarms.stop_order',
      (tester) async {
        await tester.pumpWidget(
          _host(
            const AuthState(
              isAuthenticated: true,
              role: 'Rider',
              permissions: [],
            ),
            const StopOrderAlarmButton(orderId: 'o1', orderNumber: 'PZV-1'),
          ),
        );
        expect(find.byKey(const ValueKey('stop-order-alarm')), findsNothing);

        await tester.pumpWidget(
          _host(
            const AuthState(
              isAuthenticated: true,
              role: 'Operator',
              permissions: ['alarms.stop_order'],
            ),
            const StopOrderAlarmButton(orderId: 'o1', orderNumber: 'PZV-1'),
          ),
        );
        expect(find.byKey(const ValueKey('stop-order-alarm')), findsOneWidget);
        expect(find.text('Stop alarm for this order'), findsOneWidget);
      },
    );

    testWidgets('the sheet offers Silent and Off and returns the choice', (
      tester,
    ) async {
      StopAlarmChoice? picked;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async => picked = await askStopOrderAlarm(
                  context,
                  orderNumber: 'PZV-9',
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('Stop alarm for #PZV-9'), findsOneWidget);
      expect(find.byKey(const ValueKey('alarm-option-Normal')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('alarm-option-Off')));
      await tester.enterText(find.byType(TextField), 'testing app');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(picked?.mode, 'Off');
      expect(picked?.reason, 'testing app');
    });

    testWidgets('TEST chip and alarm note render; nothing for a normal order', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                OrderAlarmTagsRow(
                  tags: OrderAlarmTags(
                    isTest: true,
                    alarmMode: 'Off',
                    changedBy: 'Ravi',
                  ),
                ),
                OrderAlarmTagsRow(tags: OrderAlarmTags()),
              ],
            ),
          ),
        ),
      );
      expect(find.text('TEST'), findsOneWidget);
      expect(find.text('Alarm off · by Ravi'), findsOneWidget);
    });
  });
}
