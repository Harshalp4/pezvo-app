import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:pezvo_app/core/network/api_response.dart';
import 'package:pezvo_app/core/theme/app_theme.dart';
import 'package:pezvo_app/features/orders/presentation/screens/service_selection_screen.dart';
import 'package:pezvo_app/features/services/data/services_repository.dart';
import 'package:pezvo_app/features/services/domain/models/fallback_services.dart';
import 'package:pezvo_app/features/services/domain/models/service_model.dart';

class _FakeServices extends ServicesRepository {
  _FakeServices() : super(Dio());
  @override
  Future<ApiResponse<List<ServiceModel>>> getServices({
    bool forceRefresh = false,
  }) async => ApiResponse.success(kFallbackServices);
}

void main() {
  late List<String> visited;

  Widget app() {
    final router = GoRouter(
      initialLocation: '/order/services',
      routes: [
        GoRoute(
          path: '/order/services',
          builder: (_, __) => const ServiceSelectionScreen(),
        ),
        GoRoute(
          path: '/order/slots',
          builder: (_, __) {
            visited.add('slots');
            return const Scaffold(body: Text('SLOTS'));
          },
        ),
      ],
    );
    return ProviderScope(
      overrides: [
        servicesRepositoryProvider.overrideWithValue(_FakeServices()),
      ],
      child: MaterialApp.router(
        theme: AppTheme.lightTheme,
        routerConfig: router,
      ),
    );
  }

  setUp(() => visited = []);
  setUpAll(() async {
    await (FontLoader('Rubik')
          ..addFont(rootBundle.load('assets/fonts/Rubik-Regular.ttf'))
          ..addFont(rootBundle.load('assets/fonts/Rubik-Bold.ttf')))
        .load();
  });

  // The cards have looping hint animations, so settle by time, not idle.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app());
    await settle(tester);
  }

  testWidgets(
    'Rider counts is pre-selected and Continue works with no services',
    (tester) async {
      await pump(tester);
      expect(find.text('Services optional'), findsOneWidget);
      expect(
        find.text('Rider will count everything at pickup'),
        findsOneWidget,
      );

      await tester.tap(find.text('Continue \u{2192}'));
      await settle(tester);
      expect(find.text('SLOTS'), findsOneWidget);
    },
  );

  testWidgets('Add items needs at least one service', (tester) async {
    await pump(tester);
    await tester.tap(find.text('Add items now'));
    await settle(tester);
    expect(find.text('Pick at least one service'), findsOneWidget);

    await tester.tap(find.text('Continue \u{2192}'));
    await settle(tester);
    expect(find.text('SLOTS'), findsNothing);
    expect(visited, isEmpty);
  });
}
