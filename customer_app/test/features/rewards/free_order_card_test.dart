import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pezvo_app/core/theme/app_theme.dart';
import 'package:pezvo_app/features/rewards/data/engagement.dart';
import 'package:pezvo_app/features/rewards/presentation/widgets/free_order_card.dart';

LoyaltyCardModel _card({int count = 0, String? code, List<LoyaltyStamp>? stamps}) =>
    LoyaltyCardModel(
      enabled: true,
      ordersNeeded: 5,
      minOrderAmount: 300,
      windowDays: 60,
      rewardCap: 300,
      rewardValidDays: 30,
      count: count,
      stamps: stamps ?? const [],
      rewardCode: code,
      rewardValue: code == null ? null : 300,
      rewardExpiresAt: code == null ? null : DateTime(2027, 1, 6),
    );

Future<void> _pump(WidgetTester t, LoyaltyCardModel card) => t.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: FreeOrderCardView(card: card, now: DateTime(2026, 12, 10)),
          ),
        ),
      ),
    );

void main() {
  testWidgets('empty card explains the rule', (t) async {
    await _pump(t, _card());
    expect(find.text('Every 6th order free'), findsOneWidget);
    expect(find.textContaining('Order 5 times within 60 days'), findsOneWidget);
    expect(find.byIcon(Icons.check_rounded), findsNothing);
    expect(find.text('USE'), findsNothing);
  });

  testWidgets('3 of 5 shows stamps and days left', (t) async {
    final s = LoyaltyStamp(
      orderNumber: 'A',
      itemsTotal: 395,
      deliveredAt: DateTime(2026, 11, 20),
      dropsOffAt: DateTime(2027, 1, 19),
    );
    await _pump(t, _card(count: 3, stamps: [s, s, s]));
    expect(find.byIcon(Icons.check_rounded), findsNWidgets(3));
    expect(find.textContaining('2 more orders of ₹300+'), findsOneWidget);
    expect(find.textContaining('first stamp lasts 40 more days'), findsOneWidget);
  });

  testWidgets('earned reward shows USE', (t) async {
    await _pump(t, _card(count: 0, code: 'FREEABC123'));
    expect(find.text('Your free order is ready'), findsOneWidget);
    expect(find.textContaining('use by 6 Jan'), findsOneWidget);
    expect(find.text('USE'), findsOneWidget);
  });
}
