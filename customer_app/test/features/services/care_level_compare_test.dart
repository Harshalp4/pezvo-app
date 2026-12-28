import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pezvo_app/core/constants/app_colors.dart';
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

/// [_iron] with Express badged "Fastest · 24 hrs" and the given style.
ServiceModel _badged(String? style) {
  final json = _iron.toJson();
  json['careLevels'] = [
    for (final l in _iron.careLevels)
      {...l.toJson(), if (l.code == 'express') 'badgeText': 'Fastest · 24 hrs'},
  ];
  if (style == null) {
    json.remove('badgeStyle');
  } else {
    json['badgeStyle'] = style;
  }
  return ServiceModel.fromJson(json);
}

Widget _cards(ServiceModel s) => CareLevelCards(
  service: s,
  selected: s.careLevels.firstWhere((l) => l.code == 'premium'),
  standardHours: 48,
  priceLabel:
      (l) => 'Shirt ₹${s.priceAt(s.garmentTypes.first, l.code).round()}',
  onSelected: (_) {},
);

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
      'Cashback',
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

  group('badge style', () {
    test('parses; older servers default to ribbon', () {
      expect(_badged(null).badgeStyle, CareBadgeStyle.ribbon);
      expect(_badged('label').badgeStyle, CareBadgeStyle.label);
      expect(_badged('NONE').badgeStyle, CareBadgeStyle.none);
      expect(_badged('banner').badgeStyle, CareBadgeStyle.ribbon);
      expect(
        ServiceModel.fromJson(_badged('label').toJson()).badgeStyle,
        CareBadgeStyle.label,
      );
    });

    testWidgets('ribbon: corner ribbons, teal and gold for Express', (t) async {
      await t.pumpWidget(_wrap(_cards(_badged('ribbon'))));
      expect(t.takeException(), isNull);
      final ribbons = t.widgetList<CareCornerRibbon>(
        find.byType(CareCornerRibbon),
      );
      expect(ribbons.map((r) => r.text), ['Recommended', 'Fastest · 24 hrs']);
      expect(ribbons.first.color, AppColors.primary);
      expect(ribbons.last.color, AppColors.accent);
      expect(find.text('RECOMMENDED'), findsOneWidget);
      expect(find.text('FASTEST · 24 HRS'), findsOneWidget);
      expect(find.byType(CareBadge), findsNothing);
      // Prices still shown, and the badge is read out.
      expect(find.text('Shirt ₹22'), findsOneWidget);
      expect(
        find.bySemanticsLabel(RegExp('Premium, Recommended')),
        findsOneWidget,
      );
    });

    testWidgets('label: the small chip next to the name', (t) async {
      await t.pumpWidget(_wrap(_cards(_badged('label'))));
      expect(find.byType(CareCornerRibbon), findsNothing);
      expect(find.byType(CareBadge), findsNWidgets(2));
      expect(find.text('RECOMMENDED'), findsOneWidget);
    });

    testWidgets('none: no badges at all', (t) async {
      await t.pumpWidget(_wrap(_cards(_badged('none'))));
      expect(find.byType(CareCornerRibbon), findsNothing);
      expect(find.byType(CareBadge), findsNothing);
      expect(find.text('RECOMMENDED'), findsNothing);
    });

    for (final style in ['ribbon', 'label', 'none']) {
      testWidgets('compare sheet follows the $style style', (t) async {
        t.view.physicalSize = const Size(390 * 3, 900 * 3);
        t.view.devicePixelRatio = 3;
        addTearDown(t.view.reset);
        final s = _badged(style);
        await t.pumpWidget(
          _wrap(
            CareCompareLink(
              service: s,
              selected: null,
              standardHours: 48,
              onChoose: (_) {},
            ),
          ),
        );
        await t.tap(find.text('Compare'));
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        expect(
          find.text('FASTEST · 24 HRS'),
          style == 'none' ? findsNothing : findsOneWidget,
        );
        expect(
          find.byType(CareBadge),
          style == 'label' ? findsNWidgets(2) : findsNothing,
        );
      });
    }

    testWidgets('the Home selector never shows badges', (t) async {
      await t.pumpWidget(
        _wrap(
          CareLevelSegmented(
            service: _badged('ribbon'),
            selected: null,
            onSelected: (_) {},
          ),
        ),
      );
      expect(find.byType(CareCornerRibbon), findsNothing);
      expect(find.text('RECOMMENDED'), findsNothing);
    });
  });
}
