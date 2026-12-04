class CreateOrderRequest {
  final String addressId;
  final String? pickupSlotId;
  // YYYY-MM-DD the slot is booked for. Slots are daily templates, so the
  // API needs the date alongside the slot id.
  final String? pickupDate;
  final List<OrderItemRequest> items;
  final bool isExpressDelivery;
  final String? specialInstructions;
  final int coinsToRedeem;
  final String? couponCode;
  final bool isUrgent;
  final bool useWallet;
  // Version of the Care & Service Terms the customer accepted at checkout.
  // Recorded on the order so the accepted version is auditable server-side.
  final String? acceptedTermsVersion;
  // "cash" | "upi": how the customer will pay after the count.
  final String paymentMethod;

  const CreateOrderRequest({
    required this.addressId,
    this.pickupSlotId,
    this.pickupDate,
    required this.items,
    this.isExpressDelivery = false,
    this.specialInstructions,
    this.coinsToRedeem = 0,
    this.couponCode,
    this.isUrgent = false,
    this.useWallet = false,
    this.acceptedTermsVersion,
    this.paymentMethod = 'cash',
  });

  /// Returns true if the pickupSlotId looks like a valid UUID (not a fallback).
  static bool _isValidGuid(String? id) {
    if (id == null) return false;
    return RegExp(
      r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
    ).hasMatch(id);
  }

  Map<String, dynamic> toJson() {
    return {
      'addressId': addressId,
      // Only send pickupSlotId if it's a real GUID (not a fallback ID)
      if (_isValidGuid(pickupSlotId)) ...{
        'pickupSlotId': pickupSlotId,
        if (pickupDate != null && pickupDate!.isNotEmpty)
          'pickupDate': pickupDate,
      },
      'items': items.map((e) => e.toJson()).toList(),
      'isExpressDelivery': isExpressDelivery,
      if (specialInstructions != null && specialInstructions!.isNotEmpty)
        'specialInstructions': specialInstructions,
      if (coinsToRedeem > 0) 'coinsToRedeem': coinsToRedeem,
      if (couponCode != null && couponCode!.isNotEmpty)
        'couponCode': couponCode,
      if (isUrgent) 'isUrgent': true,
      if (useWallet) 'useWallet': true,
      if (acceptedTermsVersion != null)
        'acceptedTermsVersion': acceptedTermsVersion,
      'paymentMethod': paymentMethod,
    };
  }

  @override
  String toString() =>
      'CreateOrderRequest(addressId: $addressId, slotId: $pickupSlotId, items: ${items.length})';
}

class OrderItemRequest {
  final String serviceId;
  final String garmentTypeId;
  final int quantity;
  final String? serviceTreatmentId;

  const OrderItemRequest({
    required this.serviceId,
    required this.garmentTypeId,
    required this.quantity,
    this.serviceTreatmentId,
  });

  Map<String, dynamic> toJson() {
    return {
      'serviceId': serviceId,
      'garmentTypeId': garmentTypeId,
      'quantity': quantity,
      if (serviceTreatmentId != null) 'serviceTreatmentId': serviceTreatmentId,
    };
  }
}
