import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

const careOptions = <String>[
  'Separate delicate items',
  'Check stains with me',
  'Fold instead of hang',
  'Call before pickup',
];

const _careKey = 'pezvo_care_preferences_v1';

final carePreferencesProvider = FutureProvider<List<String>>((ref) async {
  final prefs = await SharedPreferences.getInstance();
  return (prefs.getStringList(_careKey) ?? [])
      .where(careOptions.contains)
      .toList();
});

Future<void> saveCarePreferences(List<String> choices) async {
  final prefs = await SharedPreferences.getInstance();
  final saved = await prefs.setStringList(
    _careKey,
    careOptions.where(choices.contains).toList(),
  );
  if (!saved) throw StateError('Unable to save care preferences');
}

/// Compose requests at checkout without losing the customer's free-text notes.
/// Idempotent so retrying a booking cannot duplicate the preferences line.
/// Adds (or replaces) a "Sending: Dry Clean, Bedsheets" line so the rider
/// knows what to expect on a count-at-pickup order.
String mergeSendingInstructions(String? notes, List<String> services) {
  final lines =
      (notes ?? '')
          .split('\n')
          .where((line) => !line.startsWith('Sending: '))
          .toList();
  if (services.isNotEmpty) lines.insert(0, 'Sending: ${services.join(', ')}');
  return lines.join('\n').trim();
}

String mergeCareInstructions(String? notes, List<String> choices) {
  final lines =
      (notes ?? '')
          .split('\n')
          .where((line) => !line.startsWith('Care requests: '))
          .toList();
  final valid = careOptions.where(choices.contains).toList();
  if (valid.isNotEmpty) lines.add('Care requests: ${valid.join('; ')}');
  return lines.join('\n').trim();
}
