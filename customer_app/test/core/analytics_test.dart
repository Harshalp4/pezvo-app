import 'package:flutter_test/flutter_test.dart';
import 'package:pezvo_app/core/services/analytics.dart';

void main() {
  tearDown(() => Analytics().resetForTest());

  test('nothing is queued before init (tests and previews stay offline)', () {
    Analytics().track('item_added', {'item_name': 'Shirt'});
    expect(Analytics().queued, isEmpty);
  });

  test('events carry name, details and time; null details are dropped', () {
    Analytics().enableForTest();
    Analytics().track('item_added', {
      'service_name': 'Dry Clean',
      'price': 79,
      'note': null,
    });
    final e = Analytics().queued.single;
    expect(e['name'], 'item_added');
    expect(e['properties'], {'service_name': 'Dry Clean', 'price': 79});
    expect(DateTime.tryParse(e['occurredAt'] as String), isNotNull);
  });

  test('screen views collapse ids and skip repeats', () {
    Analytics().enableForTest();
    Analytics().screen('/order/3f2a9c1e-77aa-4b1e-9b1c-1234567890ab/detail');
    Analytics().screen('/order/3f2a9c1e-77aa-4b1e-9b1c-1234567890ab/detail');
    Analytics().screen('/home/services/42');
    final screens = Analytics().queued.map((e) => e['screen']).toList();
    expect(screens, ['/order/:id/detail', '/home/services/:id']);
    // Later events are tagged with the current screen.
    Analytics().track('item_added');
    expect(Analytics().queued.last['screen'], '/home/services/:id');
  });

  test('normalizePath keeps names and strips query strings', () {
    expect(Analytics.normalizePath('/home/services?tab=1'), '/home/services');
    expect(Analytics.normalizePath('/'), '/');
  });
}
