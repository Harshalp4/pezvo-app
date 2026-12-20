import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pezvo_app/core/theme/app_theme.dart';
import 'package:pezvo_app/features/auth/domain/models/heard_from.dart';
import 'package:pezvo_app/features/auth/presentation/widgets/heard_from_picker.dart';

void main() {
  const withPeople = HeardFromOptions(
    salespeople: [SalespersonOption(id: 'c1', name: 'Asha')],
  );

  group('HeardFromOptions', () {
    test('parses the API payload', () {
      final o = HeardFromOptions.fromJson({
        'options': ['YouTube', ' ', 'Pezvo salesperson'],
        'salespeople': [
          {'id': 'c1', 'name': 'Asha'},
          {'id': '', 'name': 'Bad'},
        ],
        'alreadyAsked': true,
      });
      expect(o.options, ['YouTube', 'Pezvo salesperson']);
      expect(o.salespeople.single.name, 'Asha');
      expect(o.alreadyAsked, isTrue);
    });

    test('falls back to the default list', () {
      final o = HeardFromOptions.fromJson({'options': []});
      expect(o.options, kDefaultHeardFromOptions);
      expect(o.options, contains(kHeardFromSalesperson));
      expect(o.options.last, kHeardFromOther);
    });
  });

  group('HeardFromSelection', () {
    test('choosing, re-tapping and switching answers', () {
      var s = const HeardFromSelection().choose('YouTube');
      expect(s.answer, 'YouTube');
      expect(s.isComplete(withPeople), isTrue);
      expect(s.toRequest(), {'answer': 'YouTube'});
      expect(s.choose('YouTube').hasAnswer, isFalse); // tap again = unselect

      s = s.choose(kHeardFromSalesperson).chooseSalesperson('c1');
      expect(s.salespersonId, 'c1');
      s = s.choose(kHeardFromOther); // switching clears the salesperson
      expect(s.salespersonId, isNull);
      expect(s.salespersonUnknown, isFalse);
    });

    test('salesperson needs a name or "don\'t remember" when names exist', () {
      final s = const HeardFromSelection().choose(kHeardFromSalesperson);
      expect(s.isComplete(withPeople), isFalse);
      expect(
        s.isComplete(const HeardFromOptions()),
        isTrue,
      ); // no names to pick
      expect(s.chooseSalesperson('c1').isComplete(withPeople), isTrue);
      expect(s.chooseSalesperson('c1').toRequest(), {
        'answer': kHeardFromSalesperson,
        'channelId': 'c1',
      });
      final unknown = s.chooseSalesperson(null);
      expect(unknown.isComplete(withPeople), isTrue);
      expect(unknown.toRequest(), {'answer': kHeardFromSalesperson});
    });

    test('"Other" sends trimmed, capped text only for Other', () {
      final s = const HeardFromSelection()
          .choose(kHeardFromOther)
          .withOtherText('  Saw your van  ');
      expect(s.toRequest(), {'answer': 'Other', 'detail': 'Saw your van'});
      expect(s.withOtherText('x' * 300).otherText.length, 100);
      expect(const HeardFromSelection().choose(kHeardFromOther).toRequest(), {
        'answer': 'Other',
      });
      expect(HeardFromSelection.skipRequest(), {'skipped': true});
    });
  });

  testWidgets('picker shows salespeople after "Pezvo salesperson"', (
    tester,
  ) async {
    var sel = const HeardFromSelection();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: StatefulBuilder(
            builder:
                (context, setState) => SingleChildScrollView(
                  child: HeardFromPicker(
                    options: withPeople,
                    selection: sel,
                    onChanged: (v) => setState(() => sel = v),
                  ),
                ),
          ),
        ),
      ),
    );
    expect(find.text('Asha'), findsNothing);
    await tester.tap(find.text(kHeardFromSalesperson));
    await tester.pump();
    expect(find.text('Asha'), findsOneWidget);
    expect(find.text('Don\u2019t remember'), findsOneWidget);
    await tester.tap(find.text('Asha'));
    await tester.pump();
    expect(sel.salespersonId, 'c1');

    await tester.tap(find.text(kHeardFromOther));
    await tester.pump();
    expect(find.text('Asha'), findsNothing);
    await tester.enterText(find.byKey(const Key('heard-from-other')), 'Van');
    expect(sel.otherText, 'Van');
  });
}
