/// Where a guest was heading when we asked them to log in (e.g. the address
/// step of a booking). After login they continue from there instead of home.
class PendingCheckout {
  PendingCheckout._();
  static String? next;

  /// The guest ticked the Care & Service Terms before being asked to log in.
  static bool termsAccepted = false;

  /// Addresses typed by a guest are kept on the device with this id prefix
  /// and saved to their account when the order is placed.
  static const guestAddressPrefix = 'guest-';

  /// Returns and clears the saved destination.
  static String? take() {
    final n = next;
    next = null;
    return n;
  }
}
