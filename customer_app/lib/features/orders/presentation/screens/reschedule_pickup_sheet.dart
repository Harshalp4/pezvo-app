import 'package:flutter/material.dart';
import 'package:pezvo_app/core/widgets/loading_overlay.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:pezvo_app/core/constants/app_colors.dart';
import 'package:pezvo_app/core/constants/app_text_styles.dart';
import 'package:pezvo_app/core/theme/app_color_scheme.dart';
import 'package:pezvo_app/core/widgets/pezvo_button.dart';
import 'package:pezvo_app/features/orders/data/orders_repository.dart';
import 'package:pezvo_app/features/orders/domain/models/slot_model.dart';
import 'package:pezvo_app/features/orders/presentation/providers/order_provider.dart';

/// Bottom sheet that lets a customer move a pre-pickup order to a different
/// date/slot. Reuses [slotsProvider] (with its expiry/fallback logic) and
/// posts to the reschedule endpoint. On success it invalidates the order
/// detail provider so the screen behind refreshes.
Future<void> showReschedulePickupSheet(
  BuildContext context, {
  required String orderId,
}) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _RescheduleSheet(orderId: orderId),
  );
}

class _RescheduleSheet extends ConsumerStatefulWidget {
  final String orderId;
  const _RescheduleSheet({required this.orderId});

  @override
  ConsumerState<_RescheduleSheet> createState() => _RescheduleSheetState();
}

class _RescheduleSheetState extends ConsumerState<_RescheduleSheet> {
  late DateTime _selectedDate;
  late List<DateTime> _dates;
  SlotModel? _selectedSlot;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _dates = List.generate(7, (i) {
      final d = now.add(Duration(days: i));
      return DateTime(d.year, d.month, d.day);
    });
    _selectedDate = now.hour >= 20 && _dates.length > 1 ? _dates[1] : _dates[0];
  }

  String _fmt(DateTime d) => DateFormat('yyyy-MM-dd').format(d);

  Future<void> _confirm() async {
    final slot = _selectedSlot;
    if (slot == null) return;
    setState(() => _submitting = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref
          .read(ordersRepositoryProvider)
          .rescheduleOrder(
            orderId: widget.orderId,
            pickupSlotId: slot.id,
            pickupDate: _fmt(_selectedDate),
          );
      ref.invalidate(orderDetailProvider(widget.orderId));
      if (!mounted) return;
      Navigator.pop(context);
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Pickup rescheduled.'),
          backgroundColor: AppColors.green,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      messenger.showSnackBar(
        SnackBar(
          content: Text('Could not reschedule: $e'),
          backgroundColor: AppColors.red,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final dateStr = _fmt(_selectedDate);
    final slotsAsync = ref.watch(slotsProvider(dateStr));
    final now = DateTime.now();

    return DraggableScrollableSheet(
      initialChildSize: 0.7,
      minChildSize: 0.5,
      maxChildSize: 0.92,
      expand: false,
      builder: (context, scrollController) {
        return Container(
          decoration: BoxDecoration(
            color: context.colors.surface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
          ),
          child: Column(
            children: [
              // Grab handle + title
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: Column(
                  children: [
                    Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: context.colors.border,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Icon(
                          Icons.event_repeat_rounded,
                          color: context.colors.primary,
                          size: 20,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'Reschedule Pickup',
                          style: AppTextStyles.heading3,
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              Expanded(
                child: ListView(
                  controller: scrollController,
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                  children: [
                    Text(
                      'SELECT DATE',
                      style: TextStyle(
                        color: context.colors.textHint,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.6,
                      ),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      height: 68,
                      child: ListView.builder(
                        scrollDirection: Axis.horizontal,
                        itemCount: _dates.length,
                        itemBuilder: (context, i) {
                          final date = _dates[i];
                          final isSelected = date == _selectedDate;
                          final isToday =
                              date == DateTime(now.year, now.month, now.day);
                          return GestureDetector(
                            onTap:
                                () => setState(() {
                                  _selectedDate = date;
                                  _selectedSlot = null;
                                }),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 180),
                              margin: const EdgeInsets.only(right: 8),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 10,
                              ),
                              constraints: const BoxConstraints(minWidth: 62),
                              decoration: BoxDecoration(
                                color:
                                    isSelected
                                        ? context.colors.primary.withOpacity(
                                          0.05,
                                        )
                                        : context.colors.surface,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color:
                                      isSelected
                                          ? context.colors.primary
                                          : context.colors.border,
                                  width: isSelected ? 2 : 1.5,
                                ),
                              ),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text(
                                    isToday
                                        ? 'TODAY'
                                        : DateFormat(
                                          'EEE',
                                        ).format(date).toUpperCase(),
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w600,
                                      color:
                                          isSelected
                                              ? context.colors.primary
                                              : context.colors.textSecondary,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    date.day.toString(),
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w700,
                                      color:
                                          isSelected
                                              ? context.colors.primary
                                              : context.colors.textPrimary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'SELECT TIME',
                      style: TextStyle(
                        color: context.colors.textHint,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.6,
                      ),
                    ),
                    const SizedBox(height: 8),
                    slotsAsync.when(
                      loading:
                          () => const Padding(
                            padding: EdgeInsets.all(32),
                            child: Center(child: AppLoader()),
                          ),
                      error:
                          (e, _) => Padding(
                            padding: const EdgeInsets.all(32),
                            child: Center(
                              child: Column(
                                children: [
                                  Icon(
                                    Icons.cloud_off_rounded,
                                    color: context.colors.textSecondary,
                                    size: 40,
                                  ),
                                  const SizedBox(height: 10),
                                  Text(
                                    'Couldn’t load pickup times',
                                    style: AppTextStyles.body.copyWith(
                                      color: context.colors.textSecondary,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  OutlinedButton.icon(
                                    onPressed:
                                        () => ref.invalidate(
                                          slotsProvider(dateStr),
                                        ),
                                    icon: const Icon(Icons.refresh_rounded),
                                    label: const Text('Retry'),
                                    style: OutlinedButton.styleFrom(
                                      minimumSize: const Size(120, 44),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      data: (slots) {
                        if (slots.isEmpty) {
                          return Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(
                              'No slots available for this day',
                              style: AppTextStyles.body.copyWith(
                                color: context.colors.textSecondary,
                              ),
                            ),
                          );
                        }
                        return Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children:
                              slots.map((slot) {
                                final isSelected = _selectedSlot?.id == slot.id;
                                final width =
                                    (MediaQuery.of(context).size.width -
                                        16 * 2 -
                                        8) /
                                    2;
                                return SizedBox(
                                  width: width,
                                  child: _SlotChip(
                                    slot: slot,
                                    isSelected: isSelected,
                                    onTap:
                                        slot.isSelectable
                                            ? () => setState(
                                              () => _selectedSlot = slot,
                                            )
                                            : null,
                                  ),
                                );
                              }).toList(),
                        );
                      },
                    ),
                  ],
                ),
              ),

              // Confirm button
              Container(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 20),
                decoration: BoxDecoration(
                  color: context.colors.surface,
                  border: Border(
                    top: BorderSide(color: context.colors.border, width: 0.5),
                  ),
                ),
                child: SafeArea(
                  top: false,
                  child: PezvoButton(
                    label:
                        _submitting
                            ? 'Rescheduling…'
                            : _selectedSlot == null
                            ? 'Select a slot'
                            : 'Confirm new pickup',
                    onPressed:
                        (_selectedSlot != null && !_submitting)
                            ? _confirm
                            : null,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _SlotChip extends StatelessWidget {
  final SlotModel slot;
  final bool isSelected;
  final VoidCallback? onTap;

  const _SlotChip({
    required this.slot,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDisabled = slot.isExpired || slot.isFull;
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        decoration: BoxDecoration(
          color:
              isSelected
                  ? context.colors.primary.withOpacity(0.05)
                  : context.colors.surface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color:
                isSelected
                    ? context.colors.primary
                    : isDisabled
                    ? context.colors.border.withOpacity(0.4)
                    : context.colors.border,
            width: isSelected ? 2 : 1.5,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              slot.displayTime,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                color:
                    isDisabled
                        ? context.colors.textHint
                        : isSelected
                        ? context.colors.primary
                        : context.colors.textPrimary,
                decoration: slot.isExpired ? TextDecoration.lineThrough : null,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              slot.isExpired
                  ? 'Expired'
                  : slot.isFull
                  ? 'Full'
                  : slot.isLow && slot.remainingCount != null
                  ? '${slot.remainingCount} left'
                  : 'Available',
              style: AppTextStyles.caption.copyWith(
                color:
                    slot.isExpired || slot.isFull
                        ? context.colors.textHint
                        : slot.isLow
                        ? AppColors.amber
                        : AppColors.green,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
