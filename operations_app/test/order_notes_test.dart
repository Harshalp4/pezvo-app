import 'package:flutter_test/flutter_test.dart';
import 'package:pezvo_operations/core/utils/order_notes.dart';

void main() {
  test('splits the Sending line from the rest of the note', () {
    final n = OrderNotes.parse(
        'Sending: Dry Clean, Home Linen\nPlease hang the blazer');
    expect(n.sending, ['Dry Clean', 'Home Linen']);
    expect(n.note, 'Please hang the blazer');
  });

  test('Sending line only → no note', () {
    final n = OrderNotes.parse('Sending: Wash & Iron');
    expect(n.sending, ['Wash & Iron']);
    expect(n.hasNote, isFalse);
  });

  test('legacy notes without a Sending line are kept whole', () {
    final n = OrderNotes.parse('Ring the bell twice');
    expect(n.hasSending, isFalse);
    expect(n.note, 'Ring the bell twice');
  });

  test('null / blank', () {
    expect(OrderNotes.parse(null).hasNote, isFalse);
    expect(OrderNotes.parse('  ').hasSending, isFalse);
  });
}
