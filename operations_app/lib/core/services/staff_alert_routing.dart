/// Loud staff alerts that are NOT a pickup to accept. They ring like a job
/// alert (urgent channel), but a tap must open the order — not the
/// "accept this pickup" screen.
///   garment_missing   — a garment was marked missing (Operator + Admin)
///   pickup_no_accept  — nobody accepted a new pickup (Operator + Admin);
///                       an operator still lands on the pickup alert so they
///                       can take it themselves, so it is not listed here.
class StaffAlertRouting {
  StaffAlertRouting._();

  static const garmentMissing = 'garment_missing';

  /// Push `type` values the background handler must draw itself.
  static bool isOurPushType(String? type) {
    final t = (type ?? '').toLowerCase();
    return t.isEmpty ||
        t.contains('job') ||
        t.contains('pickup') || // pickup_reminder / pickup_escalation / pickup_no_accept
        t.contains('garment') || // garment_missing
        t.contains('alert');
  }

  /// True for alerts whose tap opens the order instead of the pickup alert.
  static bool opensOrder(String? kind) => (kind ?? '').toLowerCase() == garmentMissing;

  /// Where a tap on an order-opening alert goes, for the signed-in role.
  static String routeFor({required String? orderId, required String? role, required String home}) {
    final canOpenOrder = role == 'FacilityStaff' || role == 'Operator';
    if (canOpenOrder && orderId != null && orderId.isNotEmpty) return '/facility/order/$orderId';
    return home;
  }
}
