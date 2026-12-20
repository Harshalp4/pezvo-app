import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pezvo_operations/core/theme/app_theme.dart';
import 'package:pezvo_operations/features/garments/domain/garment_check.dart';
import 'package:pezvo_operations/features/garments/domain/tag_check.dart';
import 'package:pezvo_operations/features/garments/presentation/screens/garment_check_screen.dart';
import 'package:pezvo_operations/features/garments/presentation/widgets/garment_ui.dart';

Map<String, dynamic> _piece(String code, {bool done = false}) => {
  'id': 'id-$code',
  'pieceCode': code,
  'label': 'Shirt',
  'colour': 'Blue',
  'done': done,
  'doneAt': done ? '2026-12-20T07:00:00Z' : null,
};

Map<String, dynamic> _list({
  bool tagged = true,
  String mode = 'required',
  List<bool> done = const [true, false, false],
}) {
  final codes = ['G-AAA111', 'G-BBB222', 'G-CCC333'];
  return {
    'orderId': 'o1',
    'orderNumber': 'PZV-1001',
    'tagged': tagged,
    'mode': mode,
    'done': done.where((d) => d).length,
    'total': tagged ? done.length : 0,
    'pieces': tagged
        ? [
            for (var i = 0; i < done.length; i++)
              _piece(codes[i], done: done[i]),
          ]
        : [],
  };
}

void main() {
  group('CheckListDto parsing', () {
    test('reads counts, mode and pieces', () {
      final l = CheckList.fromJson(_list(mode: 'Optional'));
      expect(l.orderNumber, 'PZV-1001');
      expect(l.mode, 'optional');
      expect(l.done, 1);
      expect(l.total, 3);
      expect(l.remaining, 2);
      expect(l.todo.map((p) => p.pieceCode), ['G-BBB222', 'G-CCC333']);
      expect(l.scanned.single.doneAt, isNotNull);
      expect(l.pieces.first.name, 'Shirt, Blue');
      expect(l.allDone, isFalse);
    });

    test('unknown mode reads as off; untagged has nothing to scan', () {
      final l = CheckList.fromJson(_list(tagged: false, mode: 'weird'));
      expect(l.mode, 'off');
      expect(l.hasTags, isFalse);
      expect(l.allDone, isTrue);
    });

    test('local duplicate matches with or without the dash', () {
      final l = CheckList.fromJson(_list());
      expect(l.alreadyDone(' g-aaa111 ')?.pieceCode, 'G-AAA111');
      expect(l.alreadyDone('GAAA111')?.pieceCode, 'G-AAA111');
      expect(l.alreadyDone('G-BBB222'), isNull); // not scanned yet
      expect(l.alreadyDone('G-ZZZ999'), isNull);
    });
  });

  group('CheckScanResultDto', () {
    test('parses and updates the list', () {
      final r = CheckScanResult.fromJson({
        'outcome': 'ok',
        'message': 'Packed',
        'pieceCode': 'G-BBB222',
        'done': 2,
        'total': 3,
        'pieces': _list(done: [true, true, false])['pieces'],
      });
      expect(r.ok, isTrue);
      final l = CheckList.fromJson(_list()).withScan(r);
      expect(l.done, 2);
      expect(l.todo.single.pieceCode, 'G-CCC333');
    });

    test('a reply without pieces leaves the list as it was', () {
      final r = CheckScanResult.fromJson({
        'outcome': 'not_a_tag',
        'message': 'That is not a Pezvo tag.',
      });
      final before = CheckList.fromJson(_list());
      final after = before.withScan(r);
      expect(after.done, 1);
      expect(after.pieces.length, 3);
    });

    test('notes per outcome', () {
      const w = CheckWording.pack;
      CheckScanResult r(String o, [String m = '']) => CheckScanResult(
        outcome: o,
        message: m,
        pieceCode: 'G-BBB222',
        pieces: CheckList.fromJson(_list()).pieces,
      );
      expect(w.noteFor(r('ok')).tone, ScanTone.ok);
      expect(w.noteFor(r('ok')).message, 'Packed: G-BBB222 · Shirt, Blue');
      expect(w.noteFor(r('already')).tone, ScanTone.info);
      final wrong = w.noteFor(
        r('wrong_order', 'This tag is for order #PZV-2002.'),
      );
      expect(wrong.tone, ScanTone.problem);
      expect(wrong.message, contains('#PZV-2002'));
      expect(wrong.message, contains('Keep it out of this bag.'));
      expect(
        CheckWording.handover.noteFor(r('wrong_order', 'Other order.')).message,
        contains('Do not give this one to the customer.'),
      );
      for (final o in ['not_found', 'voided', 'not_a_tag', 'invalid']) {
        expect(w.noteFor(r(o)).tone, ScanTone.problem, reason: o);
        expect(w.noteFor(r(o)).message, isNotEmpty, reason: o);
      }
      expect(w.progress(3, 5), '3 of 5 packed');
      expect(CheckWording.handover.progress(3, 5), '3 of 5 handed over');
    });
  });

  group('gating', () {
    CheckList l({
      String mode = 'required',
      bool tagged = true,
      bool all = false,
    }) => CheckList.fromJson(
      _list(
        mode: mode,
        tagged: tagged,
        done: all ? [true, true, true] : [true, false, false],
      ),
    );

    test('handover follows the setting', () {
      expect(handoverGate(l(mode: 'off')), CheckGate.none);
      expect(handoverGate(l(tagged: false, mode: 'required')), CheckGate.none);
      expect(handoverGate(l(mode: 'optional')), CheckGate.optional);
      expect(handoverGate(l(mode: 'required')), CheckGate.required);
    });

    test('pack is required whenever the order has tags', () {
      expect(packGate(l(mode: 'off')), CheckGate.required);
      expect(packGate(l(tagged: false)), CheckGate.none);
    });

    test('required: continue only when all done, never skip', () {
      expect(canFinishCheck(l(), CheckGate.required), isFalse);
      expect(canSkipCheck(l(), CheckGate.required), isFalse);
      expect(canFinishCheck(l(all: true), CheckGate.required), isTrue);
    });

    test('optional: skip allowed until all done', () {
      final o = l(mode: 'optional');
      expect(canSkipCheck(o, CheckGate.optional), isTrue);
      expect(canFinishCheck(o, CheckGate.optional), isTrue);
      expect(
        canSkipCheck(l(mode: 'optional', all: true), CheckGate.optional),
        isFalse,
      );
    });

    test('server refusals are recognised', () {
      expect(
        isPackCheckRefusal(
          'Pack check: scan every garment tag before marking Ready (2 not scanned yet).',
        ),
        isTrue,
      );
      expect(isPackCheckRefusal('Order not found'), isFalse);
      expect(isPackCheckRefusal(null), isFalse);
      expect(
        isHandoverRefusal('Scan every garment tag at handover (1 left).'),
        isTrue,
      );
      expect(isHandoverRefusal('Invalid delivery OTP'), isFalse);
    });
  });

  group('GarmentCheckScreen', () {
    Future<List<bool?>> pump(
      WidgetTester t, {
      required Map<String, dynamic> list,
      required CheckGate Function(CheckList) gate,
      CheckWording wording = CheckWording.pack,
      Future<CheckScanResult> Function(String)? scan,
      Future<void> Function()? onFinish,
    }) async {
      t.view.physicalSize = const Size(1170, 2532);
      t.view.devicePixelRatio = 3;
      addTearDown(t.view.reset);
      final popped = <bool?>[];
      await t.pumpWidget(
        ProviderScope(
          overrides: [onlineProvider.overrideWith((ref) => Stream.value(true))],
          child: MaterialApp(
            theme: AppTheme.light,
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () async {
                      final r = await Navigator.of(context).push<bool>(
                        MaterialPageRoute(
                          builder: (_) => GarmentCheckScreen(
                            wording: wording,
                            load: () async => CheckList.fromJson(list),
                            scan:
                                scan ??
                                (c) async => const CheckScanResult(
                                  outcome: 'invalid',
                                  message: '',
                                ),
                            gateOf: gate,
                            finishLabel: 'All packed — Mark Ready',
                            onFinish: onFinish ?? () async {},
                            scannerBuilder: (onCode) => TextField(
                              key: const Key('code'),
                              onSubmitted: onCode,
                            ),
                          ),
                        ),
                      );
                      popped.add(r);
                    },
                    child: const Text('open'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
      return popped;
    }

    testWidgets('pack: scan ticks off, wrong order shows red banner, '
        'then Mark Ready', (t) async {
      var finished = 0;
      await pump(
        t,
        list: _list(done: [true, true, false]),
        gate: packGate,
        scan: (code) async => code == 'G-CCC333'
            ? CheckScanResult.fromJson({
                'outcome': 'ok',
                'message': '',
                'pieceCode': 'G-CCC333',
                'done': 3,
                'total': 3,
                'pieces': _list(done: [true, true, true])['pieces'],
              })
            : const CheckScanResult(
                outcome: 'wrong_order',
                message: 'This tag belongs to order #PZV-2002.',
              ),
        onFinish: () async => finished++,
      );
      expect(find.text('Pack check · #PZV-1001'), findsOneWidget);
      expect(find.text('2 of 3 packed'), findsOneWidget);
      expect(find.text('Scan all tags to continue (1 left)'), findsOneWidget);

      await t.enterText(find.byKey(const Key('code')), 'G-OTHER1');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      expect(
        find.text(
          'This tag belongs to order #PZV-2002. Keep it out of this bag.',
        ),
        findsOneWidget,
      );

      await t.enterText(find.byKey(const Key('code')), 'G-CCC333');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      expect(find.text('3 of 3 packed'), findsOneWidget);
      await t.tap(find.text('All packed — Mark Ready'));
      await t.pumpAndSettle();
      expect(finished, 1);
      expect(find.text('open'), findsOneWidget); // back on previous screen
    });

    testWidgets('handover optional: skip continues', (t) async {
      final popped = await pump(
        t,
        list: _list(mode: 'optional'),
        gate: handoverGate,
        wording: CheckWording.handover,
      );
      expect(find.text('Hand over · #PZV-1001'), findsOneWidget);
      expect(find.text('1 of 3 handed over'), findsOneWidget);
      await t.tap(find.text('Continue without scanning'));
      await t.pumpAndSettle();
      expect(popped, [true]);
    });

    testWidgets('handover required: no skip, continue locked', (t) async {
      await pump(
        t,
        list: _list(mode: 'required'),
        gate: handoverGate,
        wording: CheckWording.handover,
      );
      expect(find.text('Continue without scanning'), findsNothing);
      final btn = t.widget<ElevatedButton>(
        find.ancestor(
          of: find.text('Scan all tags to continue (2 left)'),
          matching: find.byWidgetPredicate((w) => w is ElevatedButton),
        ),
      );
      expect(btn.onPressed, isNull);
    });

    testWidgets('finish error is shown and the screen stays', (t) async {
      await pump(
        t,
        list: _list(done: [true, true, true]),
        gate: packGate,
        onFinish: () async => throw Exception('nope'),
      );
      await t.tap(find.text('All packed — Mark Ready'));
      await t.pumpAndSettle();
      expect(
        find.text('Could not save. Check your internet and try again.'),
        findsOneWidget,
      );
      expect(find.text('3 of 3 packed'), findsOneWidget);
    });
  });
}
