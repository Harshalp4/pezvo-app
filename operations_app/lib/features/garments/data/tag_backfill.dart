// "Create tags" for orders already at the shop that have none yet (e.g.
// they arrived while garment tags were switched off). Uses only existing
// endpoints, and the server's generate only fills MISSING pieces per line:
// existing tags and codes are never changed.

import 'package:pezvo_operations/core/network/api_response.dart';
import 'package:pezvo_operations/features/garments/data/garment_repository.dart';
import 'package:pezvo_operations/features/garments/domain/garment_models.dart';

/// Same rule as the server (GarmentService.EnrolBlock): tagging is on, the
/// order has no tags yet, and it is at the shop but not past intake —
/// handed over (PickedUp) or "At shop" (InProcess / AtFacility).
bool canBackfillTags({
  required bool enrolled,
  required String wireStatus,
  required bool handedOver,
  required String mode,
}) {
  if (enrolled || mode == 'off') return false;
  return switch (wireStatus) {
    'PickedUp' => handedOver,
    'InProcess' || 'AtFacility' => true,
    _ => false,
  };
}

class BackfillResult {
  final bool ok;
  final int created;
  final String message;
  const BackfillResult(this.ok, this.created, this.message);
}

int _tops(GarmentOrder o) => o.activePieces.where((p) => !p.isComponent).length;

/// One tap: confirm billed counts if nobody counted yet (the bag was already
/// accepted at the shop), then create the missing tags.
Future<BackfillResult> createMissingTags(
  GarmentRepository repo,
  String orderId,
) async {
  try {
    var o = await repo.getOrder(orderId);
    if (!o.trackingAvailable) {
      return BackfillResult(
        false,
        0,
        o.cannotEnrolReason ?? 'Tags are not available for this order.',
      );
    }
    if (o.isAwaitingCount || o.lines.isEmpty) {
      return const BackfillResult(
        false,
        0,
        'Items were not recorded. Open the order and add them first.',
      );
    }
    final before = _tops(o);
    if (o.countCheckedAt == null) {
      o = await repo.recordCount(
        orderId,
        {for (final l in o.lines) l.orderItemId: l.quantity},
        note: 'Billed quantities confirmed when adding tags at the shop.',
      );
    }
    if (o.openDiscrepancies.isNotEmpty) {
      return const BackfillResult(
        false,
        0,
        'There is a count difference to resolve first. Open the order\'s tags.',
      );
    }
    final g = await repo.generate(orderId);
    final created = _tops(g) - before;
    return BackfillResult(
      true,
      created,
      created <= 0
          ? 'Tags were already complete.'
          : '$created tag${created == 1 ? '' : 's'} created. Print them next.',
    );
  } catch (e) {
    return BackfillResult(false, 0, apiErrorMessage(e));
  }
}
