import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'providers/create_order_provider.dart';

const _summaryPath = '/order/summary';

/// True when the Order Summary is already open somewhere below the current
/// screen (the customer came from it to add items or change something).
bool summaryIsOpenBelow(BuildContext context) {
  final matches = GoRouter.of(context).routerDelegate.currentConfiguration;
  final locations = matches.matches.map((m) => m.matchedLocation).toList();
  final idx = locations.lastIndexOf(_summaryPath);
  return idx >= 0 && idx < locations.length - 1;
}

/// Where to go after the customer finishes picking items.
///
/// When the booking already has a time and an address (the home quick-book
/// flow), go to the summary — back to it if it's open below, else open it —
/// instead of making the customer pick the time and address again. With a
/// time but no address, go to the address step. Otherwise continue the normal
/// flow to the slot picker.
/// Pops back to the Order Summary when it's open below. True if it did.
///
/// Counts the screens above the summary in the router's stack and pops
/// exactly those (pushed pages get random keys, so they can't be matched by
/// key).
bool backToSummaryIfOpen(BuildContext context) {
  final router = GoRouter.of(context);
  final matches = router.routerDelegate.currentConfiguration.matches;
  final locations = matches.map((m) => m.matchedLocation).toList();
  final idx = locations.lastIndexOf(_summaryPath);
  if (idx < 0 || idx == locations.length - 1) return false;
  for (var i = locations.length - 1; i > idx; i--) {
    if (router.canPop()) router.pop();
  }
  return true;
}

void continueAfterItems(BuildContext context, WidgetRef ref) {
  final flow = ref.read(createOrderFlowProvider);
  // A time picked earlier and left in the draft may have passed since.
  final slot = flow.selectedSlot;
  final slotValid = slot != null && slotStillAhead(slot.date, slot.startTime);
  final hasBooking = slotValid && flow.selectedAddress != null;
  if (hasBooking && backToSummaryIfOpen(context)) return;
  // Started from the home booking card: the time is already chosen, so skip
  // the slot picker.
  if (hasBooking) {
    context.push(_summaryPath);
    return;
  }
  if (slotValid) {
    context.push('/order/address');
    return;
  }
  context.push('/order/slots');
}

/// True when a slot on [date] (YYYY-MM-DD) starting at [startTime]
/// ("08:00", "08:00:00" or "08:00 AM") hasn't started yet.
bool slotStillAhead(String date, String startTime, {DateTime? now}) {
  final d = DateTime.tryParse(date);
  if (d == null) return false;
  final bits = startTime.trim().split(' ');
  final hm = bits.first.split(':');
  var h = int.tryParse(hm.first) ?? 0;
  final m = hm.length > 1 ? int.tryParse(hm[1]) ?? 0 : 0;
  final period = bits.length > 1 ? bits[1].toUpperCase() : '';
  if (period == 'PM' && h != 12) h += 12;
  if (period == 'AM' && h == 12) h = 0;
  return DateTime(d.year, d.month, d.day, h, m).isAfter(now ?? DateTime.now());
}
