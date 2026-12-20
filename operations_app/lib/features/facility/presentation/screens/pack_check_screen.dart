import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:pezvo_operations/core/constants/app_colors.dart';
import 'package:pezvo_operations/features/facility/data/facility_repository.dart';
import 'package:pezvo_operations/features/facility/presentation/providers/facility_provider.dart';
import 'package:pezvo_operations/features/garments/data/garment_repository.dart';
import 'package:pezvo_operations/features/garments/domain/garment_check.dart';
import 'package:pezvo_operations/features/garments/presentation/screens/garment_check_screen.dart';
import 'package:pezvo_operations/features/garments/presentation/widgets/print_flow.dart';

/// Shop "Pack check": scan every garment tag into the bag, then mark the
/// order Ready from here. Pops `true` once the order is Ready.
class PackCheckScreen extends ConsumerWidget {
  final String orderId;
  final CheckList? initial;
  const PackCheckScreen({super.key, required this.orderId, this.initial});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final garments = ref.read(garmentRepositoryProvider);
    return GarmentCheckScreen(
      wording: CheckWording.pack,
      initial: initial,
      load: () => garments.getPackList(orderId),
      scan: (code) => garments.packScan(orderId, code),
      gateOf: packGate,
      reprintTag: (p) => reprintDamagedTag(context, ref, p.id),
      confirmByHand: (p, reason) =>
          garments.packManual(orderId, p.id, reason),
      missingPhoto: true,
      reportMissing: (p, report) async {
        await garments.markMissing(
          p.id,
          reason: report.reasonCode,
          note: report.note,
        );
        final photo = report.photoPath;
        if (photo != null) {
          // The report is saved; a failed photo upload must not undo it.
          try {
            await garments.uploadMissingPhoto(p.id, XFile(photo));
          } catch (_) {}
        }
        ref.read(facilityOrdersProvider.notifier).loadOrders();
        ref.invalidate(garmentOrderProvider(orderId));
        return null; // reload the pack list
      },
      markFound: (p) async {
        final r = await garments.markFound(p.id);
        ref.read(facilityOrdersProvider.notifier).loadOrders();
        ref.invalidate(garmentOrderProvider(orderId));
        return r.message;
      },
      finishLabel: 'All packed — Mark Ready',
      onFinish: () async {
        final messenger = ScaffoldMessenger.of(context);
        await ref
            .read(facilityRepositoryProvider)
            .updateStatus(orderId, 'Ready');
        ref.read(facilityOrdersProvider.notifier).loadOrders();
        ref.invalidate(facilityStatsProvider);
        ref.invalidate(facilityOrderDetailProvider(orderId));
        messenger.showSnackBar(
          const SnackBar(
            content: Text('Packed and marked Ready.'),
            backgroundColor: AppColors.green,
          ),
        );
      },
    );
  }
}

/// Fetches the pack list for [orderId]. Returns it when the order has tags
/// (a pack check is needed), null when it has none. If the list can't be
/// read, returns null too: the server still refuses "Ready" for an
/// unchecked tagged order, and that refusal opens the pack check.
Future<CheckList?> packCheckNeeded(WidgetRef ref, String orderId) async {
  try {
    final l = await ref.read(garmentRepositoryProvider).getPackList(orderId);
    return packGate(l) == CheckGate.none ? null : l;
  } catch (_) {
    return null;
  }
}

/// Opens the pack check. Resolves `true` when the order was marked Ready.
Future<bool> openPackCheck(
  BuildContext context,
  String orderId, {
  CheckList? initial,
}) async {
  final r = await GoRouter.of(
    context,
  ).push<bool>('/facility/order/$orderId/pack', extra: initial);
  return r == true;
}
