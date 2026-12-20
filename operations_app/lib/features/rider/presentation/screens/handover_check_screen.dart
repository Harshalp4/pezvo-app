import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:pezvo_operations/features/garments/domain/garment_check.dart';
import 'package:pezvo_operations/features/garments/presentation/screens/garment_check_screen.dart';
import 'package:pezvo_operations/features/rider/data/rider_repository.dart';

/// Rider "Hand over" check at the door: scan each garment tag as it is
/// given to the customer. Optional or required by the handover setting.
/// Pops `true` when the rider may go on to the delivery code.
class HandoverCheckScreen extends ConsumerWidget {
  final String assignmentId;
  final CheckList? initial;
  const HandoverCheckScreen({
    super.key,
    required this.assignmentId,
    this.initial,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.read(riderRepositoryProvider);
    return GarmentCheckScreen(
      wording: CheckWording.handover,
      initial: initial,
      load: () => repo.getHandoverList(assignmentId),
      scan: (code) => repo.handoverScan(assignmentId, code),
      gateOf: handoverGate,
      confirmByHand: (p, reason) =>
          repo.handoverManual(assignmentId, p.id, reason),
      // No photo and no "Found it" for riders: scanning the tag of a
      // missing garment adds it back on the server.
      reportMissing: (p, report) => repo.handoverMissing(
        assignmentId,
        p.id,
        reason: report.reasonCode,
        note: report.note,
      ),
      finishLabel: 'All handed over — Continue',
      skipLabel: 'Continue without scanning',
      onFinish: () async {},
    );
  }
}

/// The handover list when this delivery needs a garment check, else null
/// (no tags, check off, or the list could not be read — confirm-delivery
/// then decides, and its refusal opens the check).
Future<CheckList?> handoverCheckNeeded(
  WidgetRef ref,
  String assignmentId,
) async {
  try {
    final l = await ref
        .read(riderRepositoryProvider)
        .getHandoverList(assignmentId);
    return handoverGate(l) == CheckGate.none ? null : l;
  } catch (_) {
    return null;
  }
}

/// Opens the handover check. Resolves `true` when the rider may continue.
Future<bool> openHandoverCheck(
  BuildContext context,
  String assignmentId, {
  CheckList? initial,
}) async {
  final r = await GoRouter.of(
    context,
  ).push<bool>('/rider/delivery/$assignmentId/handover', extra: initial);
  return r == true;
}
