/// What each care level promises, in one place. The server normally sends
/// the wording (`items[].carePromise`); these are the fallbacks for older
/// servers or a missing value.
library;

import 'package:intl/intl.dart';

const regularCarePromise = 'Washed, ironed & neatly folded';
const premiumCarePromise =
    'Hand finish · hung on separate rack · delivered in garment bag';

String? _clean(String? s) {
  final t = s?.trim();
  return t == null || t.isEmpty ? null : t;
}

/// "regular" / "premium" / "express" (lower-case), or null.
String? normalizeCareCode(String? code) => _clean(code)?.toLowerCase();

/// Premium and Premium Express both get the premium handling.
bool isPremiumCare(String? code) {
  final c = normalizeCareCode(code);
  return c == 'premium' || c == 'express';
}

/// "Regular" / "Premium" / "Express" — the server's name when it sent one.
String? careLevelDisplayName(String? code, [String? name]) {
  final n = _clean(name);
  if (n != null) return n;
  switch (normalizeCareCode(code)) {
    case 'regular':
      return 'Regular';
    case 'premium':
      return 'Premium';
    case 'express':
      return 'Express';
    default:
      return null;
  }
}

/// "Ready by 6:00 PM, 22 Dec" (local time).
String readyByLabel(DateTime promisedBy) =>
    'Ready by ${DateFormat('h:mm a, d MMM').format(promisedBy.toLocal())}';

/// The short promise for a care level when the server didn't send one.
/// null for an unknown level (or Express with nothing to go on).
String? defaultCarePromise(
  String? code, {
  DateTime? promisedBy,
  int? turnaroundHours,
}) {
  switch (normalizeCareCode(code)) {
    case 'regular':
      return regularCarePromise;
    case 'premium':
      return premiumCarePromise;
    case 'express':
      if (promisedBy != null) return readyByLabel(promisedBy);
      if (turnaroundHours != null && turnaroundHours > 0) {
        return 'Ready in $turnaroundHours hrs';
      }
      return null;
    default:
      return null;
  }
}

/// The server's [promise] when present, else the default for [code].
String? carePromiseFor({
  String? promise,
  String? code,
  DateTime? promisedBy,
  int? turnaroundHours,
}) =>
    _clean(promise) ??
    defaultCarePromise(
      code,
      promisedBy: promisedBy,
      turnaroundHours: turnaroundHours,
    );
