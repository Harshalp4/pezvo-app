import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pezvo_app/core/theme/app_theme.dart';
import 'package:pezvo_app/features/auth/presentation/widgets/concierge_hero.dart';

void main() {
  testWidgets('all four branded stages load without cropping or a dark fade', (
    tester,
  ) async {
    expect(ConciergeStage.values.map((s) => s.assetPath).toSet(), hasLength(4));
    for (final stage in ConciergeStage.values) {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: Scaffold(
              body: SizedBox(
                width: 320,
                height: 240,
                child: ConciergeHero(stage: stage),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final image = tester.widget<Image>(find.byType(Image));
      expect((image.image as AssetImage).assetName, stage.assetPath);
      expect(image.fit, BoxFit.contain);
      expect(find.byType(ShaderMask), findsNothing);
      expect(tester.takeException(), isNull);
    }
  });
}
