// Care / slot / area tags for a rider job card, so the rider job list can be
// filtered, sorted and grouped with the shared ops list helpers.

import 'package:pezvo_operations/core/care/care_levels.dart';
import 'package:pezvo_operations/core/care/ops_list_filter.dart';
import 'package:pezvo_operations/features/rider/domain/models/job_model.dart';

/// Which list a job card came from: 'pickup' | 'delivery' | 'atFacility'.
/// Pickups still to be collected use the pickup slot; deliveries use the
/// delivery slot (when set). Bags being carried to the shop, bags at the
/// shop and deliveries without a delivery time sit under "No slot".
OpsTags riderJobTags(AssignmentModel job, String listType) {
  final o = job.order;
  final waitingPickup = listType == 'pickup' &&
      job.type.toLowerCase() != 'delivery' &&
      job.status != 'InTransitToFacility';
  final isDelivery =
      listType == 'delivery' || job.type.toLowerCase() == 'delivery';
  return OpsTags(
    care: o?.careKind ?? CareKind.regular,
    slot: isDelivery
        ? o?.deliverySlot
        : (waitingPickup ? o?.pickupSlot : null),
    area: deriveArea(
      apiArea: o?.area,
      city: job.address?.city,
      addressLine2: job.address?.addressLine2,
    ),
    premiumCount: o?.premiumCount ?? 0,
    totalCount: o?.totalCount ?? 0,
  );
}

/// Handling cue context for a rider job card.
CareCueFor riderCueFor(String listType) =>
    listType == 'delivery' ? CareCueFor.riderDelivery : CareCueFor.riderPickup;

/// "Deliver: Mon 22 Dec · 10 AM–12 PM" — delivery card / detail line.
String deliverSlotLine(OpsSlot slot, DateTime now) =>
    'Deliver: ${slot.fullLabel(now)}';
