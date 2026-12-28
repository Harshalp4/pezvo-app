import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/router/pending_checkout.dart';
import '../../../../core/theme/app_color_scheme.dart';
import '../providers/create_order_provider.dart';
import '../providers/saved_booking_provider.dart';

/// "4 items · Sat 3 Jan, 10–12 PM" (only the parts that are chosen).
String savedBookingLabel(CreateOrderFlowState flow) {
  final parts = <String>[];
  final n = flow.totalItemCount;
  if (n > 0) parts.add('$n item${n == 1 ? '' : 's'}');
  if (flow.isUrgent) {
    parts.add('As soon as possible');
  } else if (flow.selectedSlot != null) {
    final slot = flow.selectedSlot!;
    final d = DateTime.tryParse(slot.date);
    const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    final day =
        d == null ? '' : '${days[d.weekday - 1]} ${d.day} ${months[d.month - 1]}, ';
    parts.add('$day${slot.shortLabel}');
  }
  return parts.join(' · ');
}

/// True when a saved, unfinished booking should be shown.
bool watchSavedBooking(WidgetRef ref) {
  final saved = ref.watch(savedBookingProvider);
  final flow = ref.watch(createOrderFlowProvider);
  return saved && PendingCheckout.hasBooking(flow);
}

/// Login screens: "🧺 Your booking is saved: 4 items · Sat 10–12".
class SavedBookingPill extends ConsumerWidget {
  const SavedBookingPill({super.key, this.margin = EdgeInsets.zero});

  final EdgeInsetsGeometry margin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!watchSavedBooking(ref)) return const SizedBox.shrink();
    final c = context.colors;
    final label = savedBookingLabel(ref.watch(createOrderFlowProvider));
    return Container(
      margin: margin,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: c.green.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: c.green.withValues(alpha: 0.30)),
      ),
      child: Text(
        '🧺 Your booking is saved: $label',
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: c.green,
          height: 1.35,
        ),
      ),
    );
  }
}

/// Home: "Continue your booking — 4 items · Sat 3 Jan, 10–12" with Continue
/// and Remove. Nothing when there's no saved booking.
class ContinueBookingCard extends ConsumerWidget {
  const ContinueBookingCard({super.key, this.margin = EdgeInsets.zero});

  final EdgeInsetsGeometry margin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!watchSavedBooking(ref)) return const SizedBox.shrink();
    final c = context.colors;
    final flow = ref.watch(createOrderFlowProvider);
    return Container(
      margin: margin,
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 8),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: c.primary.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Continue your booking',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: c.textPrimary,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            savedBookingLabel(flow),
            style: TextStyle(fontSize: 13, color: c.textSecondary),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed:
                    () => ref.read(savedBookingProvider.notifier).remove(),
                child: Text('Remove', style: TextStyle(color: c.textSecondary)),
              ),
              const SizedBox(width: 4),
              FilledButton(
                onPressed: () {
                  final step = PendingCheckout.stepFor(
                    ref.read(createOrderFlowProvider),
                  );
                  if (step != null) context.push(step);
                },
                child: const Text('Continue →'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
