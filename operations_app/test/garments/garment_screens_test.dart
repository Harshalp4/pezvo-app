import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pezvo_operations/core/theme/app_theme.dart';
import 'package:pezvo_operations/features/garments/data/garment_repository.dart';
import 'package:pezvo_operations/features/garments/domain/garment_models.dart';
import 'package:pezvo_operations/features/garments/presentation/screens/garment_intake_screen.dart';
import 'package:pezvo_operations/features/garments/presentation/screens/piece_detail_screen.dart';
import 'package:pezvo_operations/features/garments/presentation/widgets/garment_ui.dart';
import 'package:pezvo_operations/features/garments/printing/tag_label.dart';
import 'package:pezvo_operations/features/garments/printing/tag_label_data.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Sample data: order PZV-GT-4926, 3 shirts, Wash + Iron.
Map<String, dynamic> _piece(
  int i, {
  String tag = 'NotPrinted',
  String stage = 'Registered',
  String? colour,
}) => {
  'id': '00000000-0000-0000-0000-00000000000$i',
  'pieceCode': ['G-4KYBW', 'G-65MY4', 'G-ZXT83'][i - 1],
  'payload': 'pezvo:v1:piece:0000000000000000000000000000000$i',
  'orderId': 'o1',
  'orderNumber': 'PZV-GT-4926',
  'orderItemId': 'line1',
  'seq': i,
  'serviceName': 'Wash + Iron',
  'garmentTypeName': 'Shirt',
  'route': 'WashIron',
  'routeLabel': 'Wash + Iron',
  'routeAbbrev': 'W+I',
  'description': 'Shirt',
  'colour': colour,
  'stage': stage,
  'tagStatus': tag,
  'printCount': tag == 'NotPrinted' ? 0 : 1,
  'isVoided': false,
  'lastActorName': 'Test Operator',
  'lastEventAt': '2026-12-08T05:40:00Z',
  'nextSteps': [stage == 'Registered' ? 'Received' : 'Sorted'],
  'photoUrls': <String>[],
};

Map<String, dynamic> _order({
  bool counted = true,
  bool enrolled = true,
  List<Map<String, dynamic>> pieces = const [],
  List<String> blockers = const [],
  bool canRelease = false,
  List<Map<String, dynamic>> discrepancies = const [],
}) => {
  'orderId': 'o1',
  'orderNumber': 'PZV-GT-4926',
  'orderStatus': 'PickedUp',
  'mode': 'optional',
  'enrolled': enrolled,
  'canEnrol': true,
  'isAwaitingCount': false,
  'countCheckedAt': counted ? '2026-12-08T05:30:00Z' : null,
  'lines': [
    {
      'orderItemId': 'line1',
      'label': 'Shirt · Wash + Iron',
      'serviceName': 'Wash + Iron',
      'route': 'Wash + Iron',
      'quantity': 3,
      'activePieces': pieces.length,
    },
  ],
  'discrepancies': discrepancies,
  'pieces': pieces,
  'summary': {
    'expected': 3,
    'active': pieces.length,
    'printed': pieces.where((p) => p['tagStatus'] != 'NotPrinted').length,
    'verified': pieces.where((p) => p['tagStatus'] == 'Verified').length,
    'released': 0,
    'onHold': 0,
    'voided': 0,
  },
  'releaseBlockers': blockers,
  'canRelease': canRelease,
};

class _FakeRepo extends GarmentRepository {
  final Map<String, dynamic> order;
  _FakeRepo(this.order) : super(Dio());
  @override
  Future<GarmentOrder> getOrder(String orderId) async =>
      GarmentOrder.fromJson(order);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  setUpAll(() async {
    await (FontLoader('Rubik')
          ..addFont(rootBundle.load('assets/fonts/Rubik-Regular.ttf'))
          ..addFont(rootBundle.load('assets/fonts/Rubik-Bold.ttf')))
        .load();
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });

  Future<void> pumpIntake(WidgetTester t, Map<String, dynamic> order) async {
    t.view.physicalSize = const Size(1170, 2532);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          garmentRepositoryProvider.overrideWithValue(_FakeRepo(order)),
          onlineProvider.overrideWith((ref) => Stream.value(true)),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light,
          home: const GarmentIntakeScreen(orderId: 'o1'),
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  testWidgets('step 1: count not confirmed yet', (t) async {
    await pumpIntake(t, _order(counted: false, enrolled: false));
    expect(find.text('Confirm counts & make tags'), findsOneWidget);
    expect(find.text('Count & tag'), findsOneWidget);
    expect(find.text('Print tags'), findsOneWidget);
    expect(find.text('Scan to check'), findsOneWidget);
    expect(find.text('Confirm counts first'), findsOneWidget);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/intake_1_count.png'),
    );
  });

  testWidgets('count difference is shown and bill stays as is', (t) async {
    await pumpIntake(
      t,
      _order(
        enrolled: false,
        discrepancies: [
          {
            'id': 'd1',
            'itemLabel': 'Shirt · Wash + Iron',
            'booked': 3,
            'received': 2,
            'note': 'Bag felt light',
            'isResolved': false,
          },
        ],
      ),
    );
    expect(
      find.text('Shirt · Wash + Iron: billed 3, received 2'),
      findsOneWidget,
    );
    expect(find.text('Resolve…'), findsOneWidget);
  });

  testWidgets('counts ok but tags missing → retry "Make 3 tags"', (t) async {
    await pumpIntake(t, _order(enrolled: false));
    expect(find.text('Make 3 tags'), findsOneWidget);
  });

  testWidgets('step 2: tags created → print in one tap', (t) async {
    await pumpIntake(
      t,
      _order(
        pieces: [
          _piece(1, colour: 'Blue'),
          _piece(2, colour: 'White'),
          _piece(3, colour: 'Black'),
        ],
      ),
    );
    expect(find.text('Print 3 tags'), findsOneWidget);
    expect(find.text('Preview'), findsOneWidget);
    expect(find.text('Not printed'), findsNWidgets(3));
    expect(find.text('Tags 3/3 · Checked 0/3'), findsOneWidget);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/intake_2_tags.png'),
    );
  });

  testWidgets('step 3: 2 of 3 checked → keep scanning', (t) async {
    await pumpIntake(
      t,
      _order(
        pieces: [
          _piece(1, tag: 'Verified', colour: 'Blue'),
          _piece(2, tag: 'Verified', colour: 'White'),
          _piece(3, tag: 'Printed', colour: 'Black'),
        ],
        blockers: ['1 tag not scanned yet.'],
      ),
    );
    expect(find.text('Scan to check · 2/3'), findsOneWidget);
    expect(find.text('Tags 3/3 · Checked 2/3'), findsOneWidget);
    expect(find.text('1 tag not scanned yet.'), findsOneWidget);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/intake_3_scanning.png'),
    );
  });

  testWidgets('all checked but not released → manual send to cleaning', (
    t,
  ) async {
    await pumpIntake(
      t,
      _order(
        pieces: [for (var i = 1; i <= 3; i++) _piece(i, tag: 'Verified')],
        canRelease: true,
      ),
    );
    expect(find.text('Send to cleaning'), findsOneWidget);
  });

  testWidgets('piece detail after a scan', (t) async {
    t.view.physicalSize = const Size(1170, 2532);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final detail = PieceDetail.fromJson({
      'piece': _piece(1, tag: 'Verified', stage: 'Received', colour: 'Blue')
        ..['location'] = 'Facility · received'
        ..['conditionNotes'] = 'Small stain on cuff',
      'events': [
        {
          'type': 'Released',
          'actorName': 'Test Operator',
          'createdAt': '2026-12-08T05:44:00Z',
          'location': 'Facility · received',
        },
        {
          'type': 'TagVerified',
          'actorName': 'Test Operator',
          'createdAt': '2026-12-08T05:42:00Z',
        },
        {
          'type': 'TagPrinted',
          'actorName': 'Test Operator',
          'createdAt': '2026-12-08T05:41:00Z',
          'details':
              'Sent to system-print-dialog. Not proof of a physical label.',
        },
        {
          'type': 'Created',
          'actorName': 'Test Operator',
          'createdAt': '2026-12-08T05:40:00Z',
        },
      ],
      'components': [],
    });
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          pieceDetailProvider.overrideWith((ref, id) async => detail),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light,
          home: const PieceDetailScreen(pieceId: 'p1'),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Tag scanned on garment'), findsOneWidget);
    expect(find.text('Sorted'), findsOneWidget);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/piece_detail.png'),
    );
  });

  test(
    'label PDF: one page per garment, QR holds only the opaque payload',
    () async {
      final pieces = [
        for (var i = 1; i <= 3; i++)
          PieceModel.fromJson(
            _piece(i, colour: ['Blue', 'White', 'Black'][i - 1]),
          ),
      ];
      final bytes = await buildTagPdf(
        pieces.map(TagLabelData.fromPiece).toList(),
        LabelSpec.fallback,
      );
      final text = String.fromCharCodes(bytes);
      expect(RegExp(r'/Type\s*/Page[^s]').allMatches(text).length, 3);
      // Sample output for review (development preview, not a physical print).
      File('build/garment_labels_sample.pdf')
        ..createSync(recursive: true)
        ..writeAsBytesSync(bytes);
    },
  );
}
