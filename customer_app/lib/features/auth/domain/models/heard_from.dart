/// "How did you hear about Pezvo?" — one optional tap during sign-up (or a
/// small card on home for customers who signed up before it existed).
const String kHeardFromSalesperson = 'Pezvo salesperson';
const String kHeardFromOther = 'Other';

const List<String> kDefaultHeardFromOptions = [
  'Instagram / Facebook',
  'YouTube',
  'Google search',
  'Friend or family',
  kHeardFromSalesperson,
  'Poster or leaflet',
  'In my society / building',
  'WhatsApp',
  kHeardFromOther,
];

class SalespersonOption {
  const SalespersonOption({required this.id, required this.name});
  final String id;
  final String name;

  factory SalespersonOption.fromJson(Map<String, dynamic> j) =>
      SalespersonOption(id: '${j['id'] ?? ''}', name: '${j['name'] ?? ''}');
}

class HeardFromOptions {
  const HeardFromOptions({
    this.options = kDefaultHeardFromOptions,
    this.salespeople = const [],
    this.alreadyAsked = false,
  });

  final List<String> options;
  final List<SalespersonOption> salespeople;
  final bool alreadyAsked;

  factory HeardFromOptions.fromJson(Map<String, dynamic> j) {
    final opts =
        (j['options'] as List? ?? const [])
            .map((e) => '$e'.trim())
            .where((e) => e.isNotEmpty)
            .toList();
    return HeardFromOptions(
      options: opts.isEmpty ? kDefaultHeardFromOptions : opts,
      salespeople:
          (j['salespeople'] as List? ?? const [])
              .whereType<Map>()
              .map((e) => SalespersonOption.fromJson(e.cast<String, dynamic>()))
              .where((s) => s.id.isNotEmpty && s.name.isNotEmpty)
              .toList(),
      alreadyAsked: j['alreadyAsked'] == true,
    );
  }
}

/// What the customer has tapped so far. Immutable; every change returns a copy.
class HeardFromSelection {
  const HeardFromSelection({
    this.answer,
    this.salespersonId,
    this.salespersonUnknown = false,
    this.otherText = '',
  });

  final String? answer;
  final String? salespersonId;
  final bool salespersonUnknown;
  final String otherText;

  static const int maxOtherLength = 100;

  bool get isSalesperson => answer == kHeardFromSalesperson;
  bool get isOther => answer == kHeardFromOther;

  /// Picking a different answer clears the follow-up choices; tapping the
  /// same answer again unselects it.
  HeardFromSelection choose(String value) =>
      value == answer
          ? const HeardFromSelection()
          : HeardFromSelection(answer: value);

  HeardFromSelection chooseSalesperson(String? id) => HeardFromSelection(
    answer: answer,
    salespersonId: id,
    salespersonUnknown: id == null,
    otherText: otherText,
  );

  HeardFromSelection withOtherText(String text) => HeardFromSelection(
    answer: answer,
    salespersonId: salespersonId,
    salespersonUnknown: salespersonUnknown,
    otherText:
        text.length > maxOtherLength ? text.substring(0, maxOtherLength) : text,
  );

  bool get hasAnswer => answer != null;

  /// Salesperson needs a name or "Don't remember" when there are names to
  /// pick from. "Other" text is optional.
  bool isComplete(HeardFromOptions options) {
    if (answer == null) return false;
    if (isSalesperson && options.salespeople.isNotEmpty) {
      return salespersonId != null || salespersonUnknown;
    }
    return true;
  }

  /// Body for POST /api/users/me/heard-from.
  Map<String, dynamic> toRequest() {
    final detail = isOther ? otherText.trim() : '';
    return {
      'answer': answer,
      if (detail.isNotEmpty) 'detail': detail,
      if (isSalesperson && salespersonId != null) 'channelId': salespersonId,
    };
  }

  static Map<String, dynamic> skipRequest() => {'skipped': true};
}
