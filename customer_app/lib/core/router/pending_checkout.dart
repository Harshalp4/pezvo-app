import '../../features/orders/data/saved_booking.dart';
import '../../features/orders/presentation/providers/create_order_provider.dart';

/// Where a guest was heading when we asked them to log in (e.g. the address
/// step of a booking). After login they continue from there instead of home.
///
/// [next] and [termsAccepted] are kept on the device with the rest of the
/// booking (see [SavedBooking]) so they survive the app closing.
class PendingCheckout {
  PendingCheckout._();

  static String? _next;
  static bool _termsAccepted = false;

  /// Called after [next] or [termsAccepted] change, to write them to the
  /// device (set by the saved booking controller).
  static void Function()? onChanged;

  static String? get next => _next;
  static set next(String? value) {
    if (value == _next) return;
    _next = value;
    onChanged?.call();
  }

  /// The guest ticked the Care & Service Terms before being asked to log in.
  static bool get termsAccepted => _termsAccepted;
  static set termsAccepted(bool value) {
    if (value == _termsAccepted) return;
    _termsAccepted = value;
    onChanged?.call();
  }

  /// The booking restored from the device at start-up (applied to the order
  /// draft when it's created), or null.
  static SavedBooking? restored;

  /// Set when we just sent a customer back to their booking after login;
  /// the review screen shows a welcome and re-checks the booking once.
  static bool justLoggedIn = false;

  /// The customer had to set up their profile (new account) on this login.
  static bool newCustomer = false;

  /// Addresses typed by a guest are kept on the device with this id prefix
  /// and saved to their account when the order is placed.
  static const guestAddressPrefix = 'guest-';

  /// Returns and clears the saved destination.
  static String? take() {
    final n = _next;
    next = null;
    return n;
  }

  /// Loads the saved booking (if any, and not expired) before the app
  /// starts, so the draft and the login screens see it straight away.
  static Future<void> restore({DateTime? now}) async {
    final b = await SavedBookingStore.load(now: now);
    restored = b;
    _next = b?.next;
    _termsAccepted = b?.termsAccepted ?? false;
  }

  /// Clears everything kept for a pending booking (in memory only; the
  /// controller removes the saved copy).
  static void clear() {
    _next = null;
    _termsAccepted = false;
    restored = null;
    justLoggedIn = false;
    newCustomer = false;
  }

  /// The furthest booking step [flow] can open: choose a time, then the
  /// address, then review & confirm. Null when there's no booking.
  static String? stepFor(CreateOrderFlowState flow) {
    if (!hasBooking(flow)) return null;
    if (flow.selectedSlot == null && !flow.isUrgent) return '/order/slots';
    if (flow.selectedAddress == null) return '/order/address';
    return '/order/summary';
  }

  /// True when [flow] holds a booking worth keeping (items or a time).
  static bool hasBooking(CreateOrderFlowState flow) =>
      flow.totalItemCount > 0 || flow.selectedSlot != null || flow.isUrgent;

  /// A guest is going to the login screen: remember to bring them back to
  /// their booking afterwards (only when there is one).
  static void rememberBooking(CreateOrderFlowState flow) {
    final step = stepFor(flow);
    if (step != null) next = step;
  }

  /// Just logged in (any method): if a booking is waiting, make sure [next]
  /// points to it and mark the welcome back. [hadSavedBooking]: a saved
  /// booking exists on the device. [needsSetup]: new account.
  static void prepareAfterLogin(
    CreateOrderFlowState flow, {
    required bool hadSavedBooking,
    required bool needsSetup,
  }) {
    if (_next == null && hadSavedBooking) {
      final step = stepFor(flow);
      if (step != null) next = step;
    }
    if (_next != null) {
      justLoggedIn = true;
      newCustomer = needsSetup;
    }
  }
}
