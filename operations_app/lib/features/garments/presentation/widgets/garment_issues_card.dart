import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pezvo_operations/core/constants/app_colors.dart';
import 'package:pezvo_operations/core/network/api_response.dart';
import 'package:pezvo_operations/features/facility/presentation/providers/facility_provider.dart';
import 'package:pezvo_operations/features/garments/data/garment_repository.dart';
import 'package:pezvo_operations/features/garments/domain/garment_models.dart';
import 'package:pezvo_operations/features/garments/domain/missing_items.dart';
import 'package:pezvo_operations/features/garments/domain/tag_check.dart';
import 'package:pezvo_operations/features/garments/presentation/widgets/check_piece_sheet.dart';
import 'package:pezvo_operations/features/garments/presentation/widgets/garment_ui.dart';
import 'package:pezvo_operations/features/garments/presentation/widgets/print_flow.dart';

/// Refreshes every screen that shows an order's garments after a change.
void refreshAfterGarmentChange(WidgetRef ref, String orderId) {
  ref.invalidate(garmentOrderProvider(orderId));
  ref.invalidate(facilityOrderDetailProvider(orderId));
  ref.read(facilityOrdersProvider.notifier).loadOrders();
}

/// "Found it": the server restores the garment and says which order it
/// belongs to. Shows that message; returns true on success.
Future<bool> markPieceFound(
  BuildContext context,
  WidgetRef ref,
  String pieceId, {
  String? orderId,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    final r = await ref.read(garmentRepositoryProvider).markFound(pieceId);
    final id = orderId ?? r.orderId;
    if (id.isNotEmpty) refreshAfterGarmentChange(ref, id);
    messenger.showSnackBar(
      SnackBar(
        content: Text(r.message),
        backgroundColor: r.delivered ? AppColors.amber : AppColors.green,
        duration: const Duration(seconds: 7),
      ),
    );
    return true;
  } catch (e) {
    messenger.showSnackBar(
      SnackBar(
        content: Text(apiErrorMessage(e, fallback: 'Could not save. Try again.')),
        backgroundColor: AppColors.red,
      ),
    );
    return false;
  }
}

/// "Returned to customer": clears the to-return flag.
Future<bool> markPieceReturned(
  BuildContext context,
  WidgetRef ref,
  String pieceId, {
  String? orderId,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    final p = await ref.read(garmentRepositoryProvider).markReturned(pieceId);
    final id = orderId ?? p.orderId;
    if (id.isNotEmpty) refreshAfterGarmentChange(ref, id);
    messenger.showSnackBar(
      const SnackBar(
        content: Text('Marked as returned to the customer.'),
        backgroundColor: AppColors.green,
      ),
    );
    return true;
  } catch (e) {
    messenger.showSnackBar(
      SnackBar(
        content: Text(apiErrorMessage(e, fallback: 'Could not save. Try again.')),
        backgroundColor: AppColors.red,
      ),
    );
    return false;
  }
}

/// Order detail: red "1 item missing" / amber "1 item to return" with the
/// garments and a Found it / Returned to customer button each. Hidden when
/// nothing is missing.
class GarmentIssuesCard extends ConsumerStatefulWidget {
  final String orderId;
  const GarmentIssuesCard({super.key, required this.orderId});

  @override
  ConsumerState<GarmentIssuesCard> createState() => _GarmentIssuesCardState();
}

class _GarmentIssuesCardState extends ConsumerState<GarmentIssuesCard> {
  final _busy = <String>{};

  Future<void> _run(String pieceId, Future<bool> Function() action) async {
    if (_busy.contains(pieceId)) return;
    setState(() => _busy.add(pieceId));
    await action();
    if (mounted) setState(() => _busy.remove(pieceId));
  }

  @override
  Widget build(BuildContext context) {
    final o = ref.watch(garmentOrderProvider(widget.orderId)).valueOrNull;
    if (o == null) return const SizedBox.shrink();
    final active = o.pieces.where((p) => !p.isVoided).toList();
    final missing = active.where((p) => p.isMissing && !p.isLost).toList();
    final lost = active.where((p) => p.isLost).toList();
    final toReturn = active.where((p) => p.returnPending).toList();
    final s = o.summary;
    final nMissing = s.missing > missing.length ? s.missing : missing.length;
    final nReturn = s.returnPending > toReturn.length
        ? s.returnPending
        : toReturn.length;
    final nLost = s.lost > lost.length ? s.lost : lost.length;
    if (nMissing == 0 && nReturn == 0 && nLost == 0) {
      return const SizedBox.shrink();
    }
    final headline = [
      ?itemsMissingText(nMissing),
      ?itemsToReturnText(nReturn),
      ?itemsLostText(nLost),
    ].join(' · ');
    final color = nMissing > 0 || nLost > 0 ? AppColors.red : AppColors.amber;
    return Container(
      key: const ValueKey('garment-issues-card'),
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .06),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: .5), width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.search_off, color: color, size: 26),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  headline,
                  style: TextStyle(
                    color: color,
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          if (nMissing > 0)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                'It doesn’t block packing or delivery. Scan its tag when it turns up.',
                style: TextStyle(color: AppColors.textSecondary, fontSize: 13.5),
              ),
            ),
          for (final p in [...missing, ...toReturn, ...lost])
            _row(p),
        ],
      ),
    );
  }

  Widget _row(PieceModel p) {
    final busy = _busy.contains(p.id);
    final flag = pieceModelFlag(p);
    final detail = [
      if (p.isMissing) p.missingReasonLabel ?? missingReasonLabel(p.missingReason),
      if (p.missingByName != null) 'by ${p.missingByName}',
      if (p.isLost && p.lostResolution != null) p.lostResolution!,
    ].join(' · ');
    final photo = p.photoUrls.isNotEmpty ? p.photoUrls.first : p.missingPhotoUrl;
    Widget button(String label, Color c, VoidCallback onTap) => SizedBox(
      height: 48,
      child: FilledButton(
        onPressed: busy ? null : onTap,
        style: FilledButton.styleFrom(
          backgroundColor: c,
          foregroundColor: Colors.white,
        ),
        child: busy
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white,
                ),
              )
            : Text(label, style: const TextStyle(fontWeight: FontWeight.w800)),
      ),
    );
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              GarmentThumb(url: photo, size: 52),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      [pieceName(p), if (p.colour != null) p.colour!].join(', '),
                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      p.pieceCode,
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (detail.isNotEmpty)
                      Text(
                        detail,
                        style: TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 13,
                        ),
                      ),
                    if (p.missingNote != null)
                      Text(
                        '“${p.missingNote}”',
                        style: TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 13,
                          fontStyle: FontStyle.italic,
                        ),
                      ),
                  ],
                ),
              ),
              if (flag != null) PieceStatusChip(flag),
            ],
          ),
          if (p.isMissing && !p.isLost) ...[
            const SizedBox(height: 8),
            button(
              'Found it',
              AppColors.green,
              () => _run(
                p.id,
                () => markPieceFound(
                  context,
                  ref,
                  p.id,
                  orderId: widget.orderId,
                ),
              ),
            ),
          ],
          if (p.returnPending) ...[
            const SizedBox(height: 8),
            button(
              'Returned to customer',
              AppColors.primary,
              () => _run(
                p.id,
                () => markPieceReturned(
                  context,
                  ref,
                  p.id,
                  orderId: widget.orderId,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// "Print bag label": QR of the order + big number, for the laundry bag.
class BagLabelButton extends ConsumerStatefulWidget {
  final String orderId;
  final bool filled;
  const BagLabelButton({super.key, required this.orderId, this.filled = false});

  @override
  ConsumerState<BagLabelButton> createState() => _BagLabelButtonState();
}

class _BagLabelButtonState extends ConsumerState<BagLabelButton> {
  bool _busy = false;

  Future<void> _print() async {
    if (_busy) return;
    setState(() => _busy = true);
    await printBagLabelNow(context, ref, widget.orderId);
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final online = ref.watch(onlineProvider).valueOrNull ?? true;
    final icon = _busy
        ? const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : const Icon(Icons.shopping_bag_outlined);
    final label = Text(
      _busy ? 'Printing…' : 'Print bag label',
      style: const TextStyle(fontWeight: FontWeight.w800),
    );
    final onPressed = _busy || !online ? null : _print;
    return SizedBox(
      width: double.infinity,
      height: 50,
      child: widget.filled
          ? ElevatedButton.icon(
              key: const ValueKey('print-bag-label'),
              onPressed: onPressed,
              icon: icon,
              label: label,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
              ),
            )
          : OutlinedButton.icon(
              key: const ValueKey('print-bag-label'),
              onPressed: onPressed,
              icon: icon,
              label: label,
            ),
    );
  }
}
