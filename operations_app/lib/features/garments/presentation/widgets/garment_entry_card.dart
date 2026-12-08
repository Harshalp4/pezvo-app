import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:pezvo_operations/core/constants/app_colors.dart';
import 'package:pezvo_operations/features/garments/data/garment_repository.dart';

/// Entry point to garment tags from the intake and order screens. Hidden when
/// garment tracking is off or the order can't join (already processing).
class GarmentEntryCard extends ConsumerWidget {
  final String orderId;
  const GarmentEntryCard({super.key, required this.orderId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final o = ref.watch(garmentOrderProvider(orderId)).valueOrNull;
    if (o == null || !o.trackingAvailable) return const SizedBox.shrink();
    final s = o.summary;
    final String title;
    final String sub;
    if (!o.enrolled) {
      title = 'Tag each garment';
      sub = o.mode == 'required'
          ? 'Required before processing · ${s.expected} piece${s.expected == 1 ? '' : 's'}'
          : 'Pilot · ${s.expected} piece${s.expected == 1 ? '' : 's'} on this bill';
    } else if (o.isReleased) {
      title = 'Garments · ${s.active}';
      sub = 'Released into processing';
    } else {
      title = 'Garment tags · ${s.verified}/${s.active} scanned';
      sub = o.releaseBlockers.isEmpty
          ? 'Ready to release'
          : o.releaseBlockers.first;
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: AppColors.primary.withValues(alpha: .08),
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () async {
            await context.push('/facility/order/$orderId/garments');
            ref.invalidate(garmentOrderProvider(orderId));
          },
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: AppColors.primary.withValues(alpha: .35),
              ),
            ),
            child: Row(
              children: [
                const Icon(Icons.qr_code_2, color: AppColors.primary, size: 30),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          color: AppColors.primary,
                          fontWeight: FontWeight.w800,
                          fontSize: 15,
                        ),
                      ),
                      Text(
                        sub,
                        style: TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 12.5,
                        ),
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right, color: AppColors.primary),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
