import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pezvo_app/core/theme/app_theme.dart';
import 'package:pezvo_app/features/home/presentation/widgets/pezvo_home_view.dart';

void main() {
  testWidgets('quick pickup opens scheduling without choosing services', (
    tester,
  ) async {
    var scheduled = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: PezvoHomeView(
          name: '',
          onBook: () => scheduled = true,
          onServices: () {},
          onOrders: () {},
          onAddress: () {},
          onSupport: () {},
          onCare: () {},
          onCart: () {},
          onRefresh: () async {},
        ),
      ),
    );
    await tester.ensureVisible(find.text('Schedule a pickup'));
    await tester.tap(find.text('Schedule a pickup'));
    expect(scheduled, isTrue);
    expect(
      find.text(
        'No item counting needed to book. Final price after inspection.',
      ),
      findsOneWidget,
    );
  });
}
