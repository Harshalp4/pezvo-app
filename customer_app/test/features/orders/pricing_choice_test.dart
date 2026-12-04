import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pezvo_app/features/orders/presentation/widgets/pricing_choice.dart';

void main() {
  testWidgets(
    'Pricing choice shows no artificial quote and remains selectable',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      bool? selected;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PricingChoiceCards(
              selected: null,
              onSelect: (value) => selected = value,
              onCompare: () {},
            ),
          ),
        ),
      );
      expect(find.text('See prices'), findsOneWidget);
      expect(find.textContaining(RegExp(r'₹\d')), findsNothing);
      await tester.tap(find.text('See prices'));
      expect(selected, isTrue);
      await tester.pump(const Duration(seconds: 3));
      expect(find.textContaining(RegExp(r'₹\d')), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
