import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/pending_checkout.dart';
import '../../orders/presentation/providers/create_order_provider.dart';
import '../../orders/presentation/providers/saved_booking_provider.dart';
import 'providers/auth_provider.dart';

/// Just logged in (any method): when a guest booking is waiting, remember to
/// open it next. Call before routing to Home or profile setup.
void prepareBookingAfterLogin(WidgetRef ref) {
  PendingCheckout.prepareAfterLogin(
    ref.read(createOrderFlowProvider),
    hadSavedBooking: ref.read(savedBookingProvider),
    needsSetup: ref.read(authProvider).needsProfileSetup,
  );
}

/// Home, with the waiting booking step (if any) opened on top so back
/// returns to Home.
void goHomeThenBooking(BuildContext context) {
  final next = PendingCheckout.take();
  context.go('/home');
  if (next != null) context.push(next);
}
