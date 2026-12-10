import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pezvo_operations/features/garments/presentation/widgets/code_scanner_view.dart';

void main() {
  late List<String> codes;

  Future<void> pumpScanner(WidgetTester t) async {
    codes = [];
    t.view.physicalSize = const Size(1080, 2400);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => Scaffold(
                      body: ListView(
                        children: [
                          CodeScannerView(
                            onCode: (c) async => codes.add(c),
                            height: 120,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('open'));
    await t.pump(const Duration(milliseconds: 500));
    await t.pump(const Duration(milliseconds: 500));
  }

  String boxText(WidgetTester t) =>
      t.widget<TextField>(find.byType(TextField)).controller!.text;

  testWidgets('typed code clears after each check and keeps focus', (t) async {
    await pumpScanner(t);
    await t.tap(find.byType(TextField));
    await t.enterText(find.byType(TextField), 'G-AAAA');
    await t.testTextInput.receiveAction(TextInputAction.search);
    await t.pump();
    expect(codes, ['G-AAAA']);
    expect(boxText(t), isEmpty);
    expect(focusedEditableText(), isNotNull);

    await t.enterText(find.byType(TextField), 'G-BBBB');
    await t.tap(find.text('Check'));
    await t.pump();
    expect(codes, ['G-AAAA', 'G-BBBB']); // not "G-AAAAG-BBBB"
    expect(boxText(t), isEmpty);
    expect(focusedEditableText(), isNotNull);
  });

  testWidgets('keys typed into the box are not taken as a handheld scan', (
    t,
  ) async {
    await pumpScanner(t);
    await t.tap(find.byType(TextField));
    await t.pump();
    for (final k in [
      LogicalKeyboardKey.keyG,
      LogicalKeyboardKey.keyA,
      LogicalKeyboardKey.keyB,
      LogicalKeyboardKey.keyC,
      LogicalKeyboardKey.keyD,
    ]) {
      await simulateKeyDownEvent(k, character: k.keyLabel.toLowerCase());
      await simulateKeyUpEvent(k);
    }
    final handled = await simulateKeyDownEvent(LogicalKeyboardKey.enter);
    await simulateKeyUpEvent(LogicalKeyboardKey.enter);
    await t.pump();
    // The box owns its Enter (so its submit clears it); the scanner
    // listener must not swallow it or check the keys itself.
    expect(handled, isFalse);
    expect(codes, isEmpty);
  });

  testWidgets('Backspace on an empty box never leaves the screen', (t) async {
    await pumpScanner(t);
    await t.tap(find.byType(TextField));
    await t.pump();
    expect(await simulateKeyDownEvent(LogicalKeyboardKey.backspace), isTrue);
    await simulateKeyUpEvent(LogicalKeyboardKey.backspace);
    await t.pump(const Duration(milliseconds: 500));
    await t.pump(const Duration(milliseconds: 500));
    expect(find.byType(CodeScannerView), findsOneWidget);

    // Nothing focused: still swallowed.
    FocusManager.instance.primaryFocus?.unfocus();
    await t.pump();
    expect(await simulateKeyDownEvent(LogicalKeyboardKey.backspace), isTrue);
    await simulateKeyUpEvent(LogicalKeyboardKey.backspace);
    await t.pump(const Duration(milliseconds: 500));
    await t.pump(const Duration(milliseconds: 500));
    expect(find.byType(CodeScannerView), findsOneWidget);

    // With text in the box, Backspace still deletes normally.
    await t.tap(find.byType(TextField));
    await t.enterText(find.byType(TextField), 'G-1');
    expect(await simulateKeyDownEvent(LogicalKeyboardKey.backspace), isTrue);
    await simulateKeyUpEvent(LogicalKeyboardKey.backspace);
    await t.pump();
    expect(boxText(t), 'G-');
  });
}
