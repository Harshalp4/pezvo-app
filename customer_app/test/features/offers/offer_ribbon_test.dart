import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pezvo_app/core/theme/app_theme.dart';
import 'package:pezvo_app/features/offers/domain/offer_ribbon.dart';
import 'package:pezvo_app/features/offers/presentation/providers/offer_ribbons_provider.dart';
import 'package:pezvo_app/features/offers/presentation/widgets/corner_sash.dart';
import 'package:pezvo_app/features/offers/presentation/widgets/offer_ribbon_bar.dart';
import 'package:pezvo_app/features/orders/presentation/providers/create_order_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Sample data only — mirrors the GET /api/offer-ribbons item shape.
Map<String, dynamic> _item(
  String id, {
  String text = '20% off your first order, up to ₹150',
  String? code = 'PEZVO20',
  List<String> screens = const ['home', 'services', 'summary'],
  bool dismissible = true,
  String style = 'gold',
  List<String> cornerServiceIds = const [],
  String? cornerLabel,
}) => {
  'id': id,
  'version': 639321398549714390,
  'text': text,
  'code': code,
  'minOrderAmount': 0,
  'maxDiscountAmount': 150,
  'discountType': 'percent',
  'discountValue': 20,
  'actionType': 'apply_code',
  'actionValue': null,
  'style': style,
  'homeStyle': 'ribbon',
  'screens': screens,
  'showSideTab': true,
  'cornerLabel': cornerLabel,
  'cornerServiceIds': cornerServiceIds,
  'cornerOnBookCard': false,
  'cornerOnRewardsCard': false,
  'endsAt': null,
  'showCountdown': false,
  'dismissible': dismissible,
};

OfferRibbonFeed _feed(List<Map<String, dynamic>> items) =>
    OfferRibbonFeed.fromBody({
      'success': true,
      'data': {
        'serverNow': DateTime.now().toUtc().toIso8601String(),
        'items': items,
      },
    });

ProviderContainer _container(List<Map<String, dynamic>> items) =>
    ProviderContainer(
      overrides: [
        offerRibbonsProvider.overrideWith((ref) async => _feed(items)),
      ],
    );

Widget _app(ProviderContainer c, Widget child, {bool reduceMotion = true}) =>
    UncontrolledProviderScope(
      container: c,
      child: MaterialApp(
        theme: AppTheme.lightTheme,
        builder:
            (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(disableAnimations: reduceMotion),
              child: child!,
            ),
        home: Scaffold(body: Center(child: child)),
      ),
    );

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('OfferRibbonFeed parsing', () {
    test('reads the envelope, drops unknown screens and codeless apply', () {
      final feed = _feed([
        _item('a', screens: ['home', 'mars', 'orders']),
        _item('b', code: null), // apply_code without a live code → skipped
        {'id': 'c'}, // no text → skipped
      ]);
      expect(feed.items.map((r) => r.id), ['a']);
      expect(feed.items.single.screens, {'home', 'orders'});
      expect(feed.items.single.savingUpTo, 150);
      expect(feed.items.single.version, isNotEmpty);
    });

    test('bad bodies become an empty feed', () {
      expect(OfferRibbonFeed.fromBody(null).items, isEmpty);
      expect(OfferRibbonFeed.fromBody('oops').items, isEmpty);
      expect(OfferRibbonFeed.fromBody({'data': null}).items, isEmpty);
    });

    test('countdown only within 7 days', () {
      final now = DateTime.utc(2026, 12, 1, 10);
      expect(
        countdownLabel(now.add(const Duration(days: 2, hours: 4)), now),
        '2d 04h',
      );
      expect(
        countdownLabel(now.add(const Duration(hours: 3, minutes: 5)), now),
        '03h 05m',
      );
      expect(countdownLabel(now.add(const Duration(days: 9)), now), isNull);
      expect(countdownLabel(null, now), isNull);
    });
  });

  group('OfferRibbonBar', () {
    testWidgets('renders nothing without ribbons', (tester) async {
      final c = _container([]);
      addTearDown(c.dispose);
      await tester.pumpWidget(_app(c, const OfferRibbonBar(screen: 'home')));
      await tester.pumpAndSettle();
      expect(find.byType(InkWell), findsNothing);
    });

    testWidgets('single ribbon shows text and APPLY', (tester) async {
      final c = _container([_item('a')]);
      addTearDown(c.dispose);
      await tester.pumpWidget(_app(c, const OfferRibbonBar(screen: 'home')));
      await tester.pumpAndSettle();
      expect(
        find.textContaining(
          '20% off your first order, up to ₹150',
          findRichText: true,
        ),
        findsWidgets,
      );
      expect(find.text('APPLY'), findsOneWidget);
      expect(find.byTooltip('Pause offers'), findsNothing);
      expect(
        find.bySemanticsLabel(RegExp(r'^Offer: 20% off.*Code PEZVO20')),
        findsOneWidget,
      );
      // Not on a screen it isn't placed on.
      await tester.pumpWidget(_app(c, const OfferRibbonBar(screen: 'profile')));
      await tester.pumpAndSettle();
      expect(find.text('APPLY'), findsNothing);
    });

    testWidgets('two ribbons become one ticker with a pause button', (
      tester,
    ) async {
      final c = _container([
        _item('a', text: 'First offer'),
        _item('b', text: 'Second offer', code: 'FLAT50'),
      ]);
      addTearDown(c.dispose);
      await tester.pumpWidget(
        _app(c, const OfferRibbonBar(screen: 'home'), reduceMotion: false),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      // One bar (two copies of each segment for the seamless loop).
      expect(find.text('First offer'), findsNWidgets(2));
      expect(find.text('Second offer'), findsNWidgets(2));
      expect(find.byTooltip('Pause offers'), findsOneWidget);
      await tester.tap(find.byTooltip('Pause offers'));
      await tester.pump();
      expect(find.byTooltip('Play offers'), findsOneWidget);
      // Remove the ticking ticker before the test ends.
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('ticker is static under reduced motion', (tester) async {
      final c = _container([
        _item('a', text: 'First offer'),
        _item('b', text: 'Second offer', code: 'FLAT50'),
      ]);
      addTearDown(c.dispose);
      await tester.pumpWidget(_app(c, const OfferRibbonBar(screen: 'home')));
      await tester.pumpAndSettle();
      expect(find.text('First offer'), findsOneWidget);
      expect(find.text('Second offer'), findsOneWidget);
      expect(find.byTooltip('Pause offers'), findsNothing);
    });

    testWidgets('applied state turns green with Undo', (tester) async {
      final c = _container([_item('a')]);
      addTearDown(c.dispose);
      await tester.pumpWidget(_app(c, const OfferRibbonBar(screen: 'home')));
      await tester.pumpAndSettle();

      await tester.tap(find.text('APPLY'));
      await tester.pumpAndSettle();
      expect(c.read(createOrderFlowProvider).couponCode, 'PEZVO20');
      expect(find.text('PEZVO20 applied · up to ₹150 off'), findsOneWidget);

      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(c.read(createOrderFlowProvider).couponCode, isNull);
      expect(find.text('APPLY'), findsOneWidget);
    });

    testWidgets('summary shows the real saving', (tester) async {
      final c = _container([_item('a')]);
      addTearDown(c.dispose);
      c.read(createOrderFlowProvider.notifier).setCouponCode('pezvo20');
      await tester.pumpWidget(
        _app(
          c,
          const OfferRibbonBar(
            screen: 'summary',
            appliedSaving: 120,
            navigateOnApply: false,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('You\'re saving ₹120 with PEZVO20'), findsOneWidget);
    });

    testWidgets('dismiss hides the ribbon for today', (tester) async {
      final c = _container([_item('a')]);
      addTearDown(c.dispose);
      await tester.pumpWidget(_app(c, const OfferRibbonBar(screen: 'home')));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Hide for today'));
      await tester.pumpAndSettle();
      expect(find.text('APPLY'), findsNothing);
      final prefs = await SharedPreferences.getInstance();
      final key = c.read(offerFeedProvider).items.single.hideKey;
      expect(prefs.getString(key), isNotNull);
    });

    testWidgets('no close button when not dismissible', (tester) async {
      final c = _container([_item('a', dismissible: false)]);
      addTearDown(c.dispose);
      await tester.pumpWidget(_app(c, const OfferRibbonBar(screen: 'home')));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Hide for today'), findsNothing);
    });
  });

  group('CornerSash', () {
    testWidgets('renders the label with semantics', (tester) async {
      final c = _container([]);
      addTearDown(c.dispose);
      await tester.pumpWidget(
        _app(
          c,
          const SizedBox(
            width: 200,
            height: 120,
            child: Stack(
              children: [
                Positioned(
                  top: 0,
                  right: 0,
                  child: CornerSash(label: 'Save 20%', radius: 16),
                ),
              ],
            ),
          ),
        ),
      );
      expect(find.text('SAVE 20%'), findsOneWidget);
      expect(find.bySemanticsLabel('Offer: Save 20%'), findsOneWidget);
      expect(tester.getSize(find.byType(CornerSash)), const Size(96, 96));
      expect(tester.takeException(), isNull);
    });

    testWidgets('small size and teal colour', (tester) async {
      final c = _container([]);
      addTearDown(c.dispose);
      await tester.pumpWidget(
        _app(
          c,
          const CornerSash(
            label: 'NEW',
            size: SashSize.small,
            color: SashColor.teal,
          ),
        ),
      );
      expect(tester.getSize(find.byType(CornerSash)), const Size(62, 62));
      expect(find.text('NEW'), findsOneWidget);
    });

    testWidgets('OfferServiceSash only on matching services', (tester) async {
      final c = _container([
        _item(
          'a',
          cornerLabel: 'SAVE 20%',
          cornerServiceIds: ['60000000-0000-0000-0000-000000000001'],
        ),
      ]);
      addTearDown(c.dispose);
      Widget card(String id) => OfferServiceSash(
        serviceId: id,
        child: const SizedBox(width: 150, height: 100),
      );
      await tester.pumpWidget(
        _app(
          c,
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              card('60000000-0000-0000-0000-000000000001'),
              card('60000000-0000-0000-0000-000000000002'),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(CornerSash), findsOneWidget);
    });
  });
}
