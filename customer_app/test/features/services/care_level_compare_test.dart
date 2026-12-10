import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pezvo_app/core/theme/app_theme.dart';
import 'package:pezvo_app/features/services/domain/models/care_level_model.dart';
import 'package:pezvo_app/features/services/domain/models/service_model.dart';
import 'package:pezvo_app/features/services/presentation/widgets/care_level_compare.dart';
import 'package:pezvo_app/features/services/presentation/widgets/care_level_picker.dart';

List<Map<String, dynamic>> _f(Map<String, bool> m) => [
  for (final e in m.entries) {'label': e.key, 'included': e.value},
];

Map<String, dynamic> _level(
  String code,
  String name,
  int hours,
  double coins,
  int order,
  Map<String, bool> features, {
  bool isDefault = false,
  String? badge,
}) => {
  'id': 'lvl-$code',
  'code': code,
  'name': name,
  'benefits': '$name benefits',
  'priceMultiplier': 1,
  'turnaroundHours': hours,
  'coinMultiplier': coins,
  'isDefault': isDefault,
  'badgeText': badge,
  'sortOrder': order,
  'pricePerPiece': 0,
  'fromPrice': 0,
  'features': _f(features),
};

// Shaped like GET /api/services for ironing with the seeded features.
final _iron = ServiceModel.fromJson({
  'id': 'iron',
  'name': 'Steam Press',
  'displayName': 'Ironing (Steam Press)',
  'description': '',
  'category': 'clothes',
  'pricePerPiece': 19,
  'sortOrder': 1,
  'careLevelsEnabled': true,
  'careLevels': [
    _level('regular', 'Regular', 48, 1, 1, {
      'Dry iron': true,
      'Folded': true,
      'Steam press': false,
      'Hangers': false,
    }),
    _level(
      'premium',
      'Premium',
      48,
      2,
      2,
      {
        'Steam press': true,
        'Crisp collar & cuffs': true,
        'Stain spot-check': true,
        'Hangers or folded': true,
      },
      isDefault: true,
      badge: 'Recommended',
    ),
    _level('express', 'Premium Express', 24, 2, 3, {
      'Everything in Premium': true,
      'Ready in 24 hrs': true,
    }),
  ],
  'garmentTypes': [
    {
      'id': 'shirt',
      'name': 'Shirt',
      'sortOrder': 1,
      'carePrices': {'regular': 15, 'premium': 22, 'express': 32},
    },
    {
      'id': 'pant',
      'name': 'Pant',
      'sortOrder': 2,
      'carePrices': {'regular': 15, 'premium': 22, 'express': 32},
    },
    {
      'id': 'saree',
      'name': 'Saree',
      'sortOrder': 3,
      'carePrices': {'regular': 47, 'premium': 68, 'express': 100},
    },
  ],
  'treatments': [],
});

CareLevelModel _lvl(String code) =>
    _iron.careLevels.firstWhere((l) => l.code == code);

Widget _wrap(Widget child) => MaterialApp(
  theme: AppTheme.lightTheme,
  home: Scaffold(body: SingleChildScrollView(child: child)),
);

void main() {
  test('levels parse features and picture; older payloads have none', () {
    expect(_lvl('regular').features, const [
      CareLevelFeature('Dry iron', true),
      CareLevelFeature('Folded', true),
      CareLevelFeature('Steam press', false),
      CareLevelFeature('Hangers', false),
    ]);
    expect(_lvl('regular').imageUrl, isNull);
    final old = CareLevelModel.fromJson({'code': 'premium', 'name': 'Premium'});
    expect(old.features, isEmpty);
    final pic = CareLevelModel.fromJson({
      'code': 'premium',
      'name': 'Premium',
      'imageUrl': 'https://x/y.jpg',
      'features': [
        {'label': ' ', 'included': true},
        {'label': 'Steam press'},
      ],
    });
    expect(pic.imageUrl, 'https://x/y.jpg');
    expect(pic.features, const [CareLevelFeature('Steam press', true)]);
  });

  test('"Everything in Premium" expands to Premium\'s ticks', () {
    final r = resolvedFeatures(_lvl('express'), _iron.sortedCareLevels);
    expect(r.map((f) => f.label), [
      'Ready in 24 hrs',
      'Steam press',
      'Crisp collar & cuffs',
      'Stain spot-check',
      'Hangers or folded',
    ]);
    expect(r.every((f) => f.included), isTrue);
  });

  test('price note names the representative item', () {
    expect(
      carePriceNote(_iron),
      'Prices shown for a shirt. Other items vary. Final bill after the '
      'rider counts; you approve it.',
    );
    expect(higherPricedItem(_iron)?.name, 'Saree');
  });

  testWidgets('level cards show ticks and crosses and the price note', (
    t,
  ) async {
    await t.pumpWidget(
      _wrap(
        CareLevelCards(
          service: _iron,
          selected: _lvl('premium'),
          standardHours: 48,
          priceLabel: (_) => '',
          onSelected: (_) {},
        ),
      ),
    );
    expect(find.text('Dry iron'), findsOneWidget);
    expect(find.text('Hangers'), findsOneWidget); // a cross, still shown
    expect(find.text('Crisp collar & cuffs'), findsOneWidget);
    expect(find.text('Regular benefits'), findsNothing); // features win
    expect(find.textContaining('Prices shown for a shirt'), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp('Hangers not included')),
      findsOneWidget,
    );
  });

  testWidgets('compare sheet: table and Choose button', (t) async {
    t.view.physicalSize = const Size(390 * 3, 900 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    CareLevelModel? chosen;
    await t.pumpWidget(
      _wrap(
        CareCompareLink(
          service: _iron,
          selected: _lvl('premium'),
          standardHours: 48,
          onChoose: (l) => chosen = l,
        ),
      ),
    );
    await t.tap(find.text('Compare'));
    await t.pumpAndSettle();

    expect(find.text('Compare care levels'), findsOneWidget);
    for (final row in [
      'Steam press',
      'Hangers',
      'Ready in',
      'Shirt',
      'Saree',
      'Coins',
    ]) {
      expect(find.text(row), findsOneWidget, reason: row);
    }
    expect(find.text('Everything in Premium'), findsNothing); // expanded
    expect(find.text('₹100'), findsOneWidget); // saree at Express
    expect(find.text('24 hrs'), findsOneWidget);
    expect(find.text('2×'), findsNWidgets(2));
    expect(find.text('Choose Premium'), findsOneWidget);

    await t.tap(find.text('Regular'));
    await t.pump();
    await t.tap(find.text('Choose Regular'));
    await t.pumpAndSettle();
    expect(chosen?.code, 'regular');
    expect(find.text('Compare care levels'), findsNothing);
  });
}
