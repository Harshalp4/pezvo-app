// Care / slot / area tags for a rider job card, so the rider job list can be
// filtered, sorted and grouped with the shared ops list helpers.

import 'package:pezvo_operations/core/care/care_levels.dart';
import 'package:pezvo_operations/core/care/ops_list_filter.dart';
import 'package:pezvo_operations/features/rider/domain/models/job_model.dart';

/// Which list a job card came from: 'pickup' | 'delivery' | 'atFacility'.
/// Only pickups still to be collected carry a slot; deliveries (no delivery
/// slot in the data), bags being carried to the shop and bags at the shop
/// sit under "No slot".
OpsTags riderJobTags(AssignmentModel job, String listType) {
  final o = job.order;
  final waitingPickup = listType == 'pickup' &&
      job.type.toLowerCase() != 'delivery' &&
      job.status != 'InTransitToFacility';
  return OpsTags(
    care: o?.careKind ?? CareKind.regular,
    slot: waitingPickup ? o?.pickupSlot : null,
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
