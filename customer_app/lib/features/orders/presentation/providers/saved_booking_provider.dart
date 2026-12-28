import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/router/pending_checkout.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../data/saved_booking.dart';
import 'create_order_provider.dart';

/// Keeps a guest's booking on the device while they book (time, address,
/// express, coupon, terms, where they were heading), so logging in, the app
/// closing or a web reload doesn't lose it. Once saved it's kept in step
/// until the order is placed, the customer removes it, logs out, or it's
/// 7 days old.
///
/// State: true while a saved, unfinished booking exists on this device
/// (Home shows "Continue your booking", login shows "Your booking is saved").
final savedBookingProvider = StateNotifierProvider<SavedBookingController, bool>(
  (ref) => SavedBookingController(ref),
);

class SavedBookingController extends StateNotifier<bool> {
  SavedBookingController(this._ref) : super(PendingCheckout.restored != null) {
    PendingCheckout.onChanged = _schedule;
    _ref.listen<CreateOrderFlowState>(
      createOrderFlowProvider,
      (_, __) => _schedule(),
    );
    _ref.listen<String?>(authProvider.select((a) => a.user?.id), (prev, next) {
      // Logged out (or the account changed): the booking isn't theirs.
      if (prev != null && prev != next) _forget();
    });
    _ref.onDispose(() {
      if (PendingCheckout.onChanged == _schedule) {
        PendingCheckout.onChanged = null;
      }
    });
  }

  final Ref _ref;
  bool _queued = false;

  /// Clock for savedAt (tests replace it).
  static DateTime Function() clock = DateTime.now;

  /// Writes are batched to one per microtask (several fields often change
  /// together).
  void _schedule() {
    if (_queued) return;
    _queued = true;
    scheduleMicrotask(() {
      _queued = false;
      if (mounted) unawaited(sync());
    });
  }

  /// Saves the current booking, or removes the saved one when the booking
  /// is empty. Signed-in customers without a saved booking are left alone
  /// (their draft is kept as before).
  Future<void> sync() async {
    final flow = _ref.read(createOrderFlowProvider);
    final signedIn = _ref.read(authProvider).isAuthenticated;
    if (signedIn && !state) return;
    if (!PendingCheckout.hasBooking(flow)) {
      if (state) {
        state = false;
        PendingCheckout.restored = null;
        await SavedBookingStore.clear();
      }
      return;
    }
    state = true;
    await SavedBookingStore.save(
      SavedBooking(
        savedAt: clock(),
        slot: flow.isUrgent ? null : flow.selectedSlot,
        urgent: flow.isUrgent,
        express: flow.isExpressDelivery,
        address: flow.selectedAddress,
        couponCode: flow.couponCode,
        termsAccepted: PendingCheckout.termsAccepted,
        next: PendingCheckout.next,
      ),
    );
  }

  /// "Remove" on Home: drops the booking and its items.
  Future<void> remove() async {
    _ref.read(createOrderFlowProvider.notifier).reset();
    await _forget();
  }

  Future<void> _forget() async {
    PendingCheckout.clear();
    if (mounted) state = false;
    await SavedBookingStore.clear();
  }
}
