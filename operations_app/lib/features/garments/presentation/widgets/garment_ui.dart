import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pezvo_operations/core/constants/app_colors.dart';
import 'package:pezvo_operations/features/garments/domain/garment_models.dart';

/// True while the device reports a network. Garment actions are online-only
/// in this pilot: nothing is marked done offline.
final onlineProvider = StreamProvider.autoDispose<bool>((ref) async* {
  final c = Connectivity();
  bool ok(List<ConnectivityResult> r) =>
      r.any((x) => x != ConnectivityResult.none);
  yield ok(await c.checkConnectivity());
  yield* c.onConnectivityChanged.map(ok);
});

class OfflineBanner extends ConsumerWidget {
  const OfflineBanner({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final online = ref.watch(onlineProvider).valueOrNull ?? true;
    if (online) return const SizedBox.shrink();
    return Container(
      width: double.infinity,
      color: AppColors.red,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: const Text(
        'Offline. Nothing is saved until you reconnect.',
        style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
      ),
    );
  }
}

/// Tag state chip: Not printed → Printed → Scanned ✓ → In processing.
class TagChip extends StatelessWidget {
  final PieceModel piece;
  const TagChip(this.piece, {super.key});

  @override
  Widget build(BuildContext context) {
    final (text, color) = piece.isVoided
        ? ('Voided', AppColors.textHint)
        : piece.isOnHold
        ? ('On hold', AppColors.red)
        : piece.isReleased
        ? (
            piece.isVerified ? 'In processing' : 'Rescan tag',
            piece.isVerified ? AppColors.primary : AppColors.amber,
          )
        : piece.isVerified
        ? ('Scanned', AppColors.green)
        : piece.isPrinted
        ? ('Printed · scan it', AppColors.amber)
        : ('Not printed', AppColors.textSecondary);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: color,
          fontSize: 11.5,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

String stageLabel(String stage) => switch (stage) {
  'Registered' => 'At intake',
  'Received' => 'Received',
  'SpecialistProcessing' => 'Specialist processing',
  'SpecialistReturned' => 'Back from specialist',
  'QualityCheck' => 'Quality check',
  'Voided' => 'Voided',
  _ => stage,
};

String eventLabel(String type) => switch (type) {
  'Created' => 'Tag created',
  'DetailsUpdated' => 'Details updated',
  'PhotoAdded' => 'Photo added',
  'ComponentAdded' => 'Part added',
  'TagPrinted' => 'Tag printed',
  'TagReprinted' => 'Tag reprinted',
  'TagPrintFailed' => 'Print failed',
  'TagVerified' => 'Tag scanned on garment',
  'Released' => 'Released into processing',
  'Voided' => 'Voided',
  _ => type,
};

/// Short centred feedback after a scan: green for ok, red for a problem.
class ScanFeedback extends StatelessWidget {
  final bool ok;
  final String message;
  const ScanFeedback({super.key, required this.ok, required this.message});

  @override
  Widget build(BuildContext context) {
    final color = ok ? AppColors.green : AppColors.red;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .1),
        border: Border.all(color: color.withValues(alpha: .5)),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(ok ? Icons.check_circle : Icons.error_outline, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                color: AppColors.textPrimary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

Future<String?> askReason(
  BuildContext context, {
  required String title,
  required List<String> presets,
  String hint = 'Reason',
}) {
  final ctrl = TextEditingController();
  String? picked;
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: AppColors.surface,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          0,
          20,
          20 + MediaQuery.of(ctx).viewInsets.bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: presets
                  .map(
                    (r) => ChoiceChip(
                      label: Text(r),
                      selected: picked == r,
                      onSelected: (_) => set(() {
                        picked = r;
                        ctrl.text = r;
                      }),
                    ),
                  )
                  .toList(),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: ctrl,
              maxLength: 300,
              style: TextStyle(color: AppColors.textPrimary),
              decoration: InputDecoration(
                labelText: hint,
                border: const OutlineInputBorder(),
              ),
            ),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton(
                onPressed: () {
                  final v = ctrl.text.trim();
                  if (v.isNotEmpty) Navigator.pop(ctx, v);
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                ),
                child: const Text('Continue'),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
