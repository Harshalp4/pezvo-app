import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:pezvo_app/core/theme/app_theme.dart';
import 'package:pezvo_app/core/router/main_shell.dart';
import 'package:pezvo_app/features/home/presentation/widgets/pezvo_home_view.dart';
import 'package:pezvo_app/features/home/presentation/widgets/care_preferences_sheet.dart';
import 'package:pezvo_app/features/home/presentation/providers/care_preferences_provider.dart';
import 'package:pezvo_app/preview/pezvo_preview_app.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  setUpAll(() async {
    final loader = FontLoader('Rubik')
      ..addFont(rootBundle.load('assets/fonts/Rubik-Regular.ttf'));
    await loader.load();
    await (FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });

  Widget home({ThemeMode mode = ThemeMode.light, double scale = 1}) =>
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.lightTheme,
        darkTheme: AppTheme.darkTheme,
        themeMode: mode,
        builder:
            (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: TextScaler.linear(scale),
                disableAnimations: true,
              ),
              child: child!,
            ),
        home: Scaffold(
          body: PezvoHomeView(
            name: '',
            onBook: () {},
            onServices: () {},
            onOrders: () {},
            onAddress: () {},
            onSupport: () {},
            onCare: () {},
            onCart: () {},
            onRefresh: () async {},
          ),
          bottomNavigationBar: PezvoNavigationBar(
            selectedIndex: 0,
            onDestinationSelected: (_) {},
          ),
        ),
      );

  for (final size in [
    const Size(375, 812),
    const Size(812, 375),
    const Size(768, 1024),
  ]) {
    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      for (final scale in [1.0, 2.0, 3.2]) {
        testWidgets(
          'home layout ${size.width}x${size.height} $mode ${scale}x',
          (tester) async {
            tester.view.physicalSize = size;
            tester.view.devicePixelRatio = 1;
            addTearDown(tester.view.resetPhysicalSize);
            addTearDown(tester.view.resetDevicePixelRatio);
            await tester.pumpWidget(home(mode: mode, scale: scale));
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
            await tester.drag(
              find.byType(SingleChildScrollView),
              const Offset(0, -1600),
            );
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
          },
        );
      }
    }
  }

  testWidgets('home labels and tap targets are accessible', (tester) async {
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final semantics = tester.ensureSemantics();

    await tester.pumpWidget(home());
    await tester.pumpAndSettle();
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    semantics.dispose();
  });

  test('care requests keep free text, deduplicate, and can be cleared', () {
    final composed = mergeCareInstructions(
      'Gate B\nCare requests: Call before pickup',
      [careOptions.first, careOptions.first, 'unknown'],
    );
    expect(composed, 'Gate B\nCare requests: Separate delicate items');
    expect(mergeCareInstructions(composed, [careOptions.first]), composed);
    expect(mergeCareInstructions(composed, []), 'Gate B');
  });

  testWidgets('care choices persist only after explicit save', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Builder(
          builder:
              (context) => Scaffold(
                body: TextButton(
                  onPressed:
                      () => showModalBottomSheet<void>(
                        context: context,
                        isScrollControlled: true,
                        builder: (_) => const CarePreferencesSheet(),
                      ),
                  child: const Text('Preferences'),
                ),
              ),
        ),
      ),
    );
    await tester.tap(find.text('Preferences'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Check stains with me'));
    await tester.tap(find.text('Save preferences'));
    await tester.pumpAndSettle();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getStringList('pezvo_care_preferences_v1'), [
      'Check stains with me',
    ]);
  });

  testWidgets('offline preview walks through pickup without placing an order', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const PezvoPreviewApp());
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Schedule a pickup'));
    await tester.tap(find.text('Schedule a pickup'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Continue'))
          .onPressed,
      isNull,
    );
    await tester.tap(find.text('Tomorrow'));
    await tester.tap(find.text('9 am – 12 pm'));
    await tester.pump();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Home · Sample address'));
    await tester.pump();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Finish preview — no booking'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Preview complete. No pickup was booked and no payment was taken.',
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  for (final mode in [ThemeMode.light, ThemeMode.dark]) {
    testWidgets('Pezvo home visual $mode', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(home(mode: mode));
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('../../../docs/screenshots/home-${mode.name}.png'),
      );
    });
  }
}
