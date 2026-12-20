import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pezvo_app/core/constants/app_colors.dart';
import 'package:pezvo_app/core/constants/app_text_styles.dart';
import 'package:pezvo_app/core/errors/app_exception.dart';
import 'package:pezvo_app/core/theme/app_color_scheme.dart';
import 'package:pezvo_app/core/widgets/loading_overlay.dart';
import 'package:pezvo_app/core/widgets/pezvo_button.dart';
import 'package:pezvo_app/features/orders/data/orders_repository.dart';
import 'package:pezvo_app/features/orders/domain/delivery_slots.dart';
import 'package:pezvo_app/features/orders/presentation/providers/delivery_slots_provider.dart';
import 'package:pezvo_app/features/orders/presentation/providers/order_provider.dart';

/// Day chips + time chips for choosing a delivery window. Only windows the
/// customer may pick ([DeliveryOptions.offerableDays]) are shown; the
/// server's suggestion is tagged "Earliest available".
class DeliverySlotPicker extends StatefulWidget {
  final DeliveryOptions options;
  final DeliveryChoice? selected;
  final ValueChanged<DeliveryChoice> onChanged;

  const DeliverySlotPicker({
    super.key,
    required this.options,
    required this.selected,
    required this.onChanged,
  });

  @override
  State<DeliverySlotPicker> createState() => _DeliverySlotPickerState();
}

class _DeliverySlotPickerState extends State<DeliverySlotPicker> {
  String? _day;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final days = widget.options.offerableDays;
    if (days.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Text(
          'No delivery times are open right now. We\u2019ll deliver at the '
          'earliest free time.',
          style: AppTextStyles.body.copyWith(color: c.textSecondary),
        ),
      );
    }
    final dayKey =
        days.any((d) => d.date == _day)
            ? _day!
            : days.any((d) => d.date == widget.selected?.date)
            ? widget.selected!.date
            : days.first.date;
    final day = days.firstWhere((d) => d.date == dayKey);
    final suggested = widget.options.suggestedChoice;

    Widget label(String text) => Text(
      text,
      style: TextStyle(
        color: c.textHint,
        fontSize: 11,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.6,
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        label('DAY'),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final d in days)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    key: ValueKey('delivery-day-${d.date}'),
                    label: Text(d.label),
                    selected: d.date == dayKey,
                    showCheckmark: false,
                    selectedColor: c.primary.withValues(alpha: 0.1),
                    side: BorderSide(
                      color: d.date == dayKey ? c.primary : c.border,
                      width: d.date == dayKey ? 1.5 : 1,
                    ),
                    labelStyle: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: d.date == dayKey ? c.primary : c.textPrimary,
                    ),
                    onSelected: (_) => setState(() => _day = d.date),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        label('TIME'),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final s in day.slots)
              Builder(
                builder: (context) {
                  final isSel =
                      widget.selected?.date == day.date &&
                      widget.selected?.slotId == s.id;
                  final isSuggested =
                      suggested?.date == day.date && suggested?.slotId == s.id;
                  return ChoiceChip(
                    key: ValueKey('delivery-slot-${day.date}-${s.id}'),
                    showCheckmark: false,
                    selected: isSel,
                    selectedColor: c.primary.withValues(alpha: 0.1),
                    side: BorderSide(
                      color: isSel ? c.primary : c.border,
                      width: isSel ? 1.5 : 1,
                    ),
                    label: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          s.label,
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            color: isSel ? c.primary : c.textPrimary,
                          ),
                        ),
                        if (isSuggested)
                          Text(
                            'Earliest available',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                              color: AppColors.green,
                            ),
                          ),
                      ],
                    ),
                    onSelected:
                        (_) => widget.onChanged(
                          widget.options.choiceFor(day.date, s.id) ??
                              DeliveryChoice(
                                date: day.date,
                                slotId: s.id,
                                startTime: s.startTime,
                                endTime: s.endTime,
                              ),
                        ),
                  );
                },
              ),
          ],
        ),
      ],
    );
  }
}

/// Shared sheet frame: handle, title, body, confirm button.
class _SheetFrame extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget body;
  final Widget? footer;

  const _SheetFrame({
    required this.title,
    this.subtitle,
    required this.body,
    this.footer,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return SafeArea(
      top: false,
      child: Container(
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        ),
        padding: EdgeInsets.fromLTRB(
          16,
          12,
          16,
          16 + MediaQuery.of(context).viewInsets.bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: c.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Icon(Icons.local_shipping_outlined, color: c.primary, size: 20),
                const SizedBox(width: 8),
                Expanded(child: Text(title, style: AppTextStyles.heading3)),
              ],
            ),
            if (subtitle != null) ...[
              const SizedBox(height: 4),
              Text(
                subtitle!,
                style: AppTextStyles.bodySmall.copyWith(color: c.textSecondary),
              ),
            ],
            const SizedBox(height: 14),
            Flexible(child: SingleChildScrollView(child: body)),
            if (footer != null) ...[const SizedBox(height: 16), footer!],
          ],
        ),
      ),
    );
  }
}

/// Booking: choose a delivery window from already-loaded [options].
/// Returns the chosen window, or null when dismissed.
Future<DeliveryChoice?> showBookingDeliveryPicker(
  BuildContext context, {
  required DeliveryOptions options,
  DeliveryChoice? current,
}) {
  return showModalBottomSheet<DeliveryChoice>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _BookingPickerSheet(options: options, current: current),
  );
}

class _BookingPickerSheet extends StatefulWidget {
  final DeliveryOptions options;
  final DeliveryChoice? current;
  const _BookingPickerSheet({required this.options, this.current});

  @override
  State<_BookingPickerSheet> createState() => _BookingPickerSheetState();
}

class _BookingPickerSheetState extends State<_BookingPickerSheet> {
  late DeliveryChoice? _choice =
      widget.options.choiceFor(widget.current?.date, widget.current?.slotId) ??
      widget.options.suggestedChoice;

  @override
  Widget build(BuildContext context) {
    return _SheetFrame(
      title: 'Choose a delivery time',
      subtitle: 'We\u2019ll bring your clothes back in this window.',
      body: DeliverySlotPicker(
        options: widget.options,
        selected: _choice,
        onChanged: (c) => setState(() => _choice = c),
      ),
      footer: SizedBox(
        width: double.infinity,
        child: PezvoButton(
          label: 'Confirm delivery time',
          onPressed:
              _choice == null ? null : () => Navigator.pop(context, _choice),
        ),
      ),
    );
  }
}

/// After booking: choose or change the order's delivery window
/// (GET /api/orders/{id}/delivery-slots, then PUT …/delivery-slot). On
/// success the order is refreshed. Returns true when saved.
Future<bool> showChangeDeliveryTimeSheet(
  BuildContext context, {
  required String orderId,
  bool choosing = false,
}) async {
  final saved = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _OrderDeliverySheet(orderId: orderId, choosing: choosing),
  );
  return saved == true;
}

class _OrderDeliverySheet extends ConsumerStatefulWidget {
  final String orderId;
  final bool choosing;
  const _OrderDeliverySheet({required this.orderId, required this.choosing});

  @override
  ConsumerState<_OrderDeliverySheet> createState() =>
      _OrderDeliverySheetState();
}

class _OrderDeliverySheetState extends ConsumerState<_OrderDeliverySheet> {
  DeliveryChoice? _choice;
  bool _touched = false;
  bool _saving = false;
  String? _error;

  Future<void> _save(DeliveryChoice choice) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref
          .read(ordersRepositoryProvider)
          .setDeliverySlot(
            orderId: widget.orderId,
            deliveryDate: choice.date,
            deliverySlotId: choice.slotId,
          );
      ref.invalidate(orderDetailProvider(widget.orderId));
      ref.read(ordersListProvider.notifier).reloadQuietly();
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.pop(context, true);
      messenger.showSnackBar(
        SnackBar(
          content: Text('Delivery set for ${choice.displayLabel()}.'),
          backgroundColor: AppColors.green,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error =
            e is AppException && e.message.trim().isNotEmpty
                ? e.message
                : 'Couldn\u2019t save the delivery time. Please try again.';
        // The window may have just filled up: show fresh times.
        _touched = false;
      });
      ref.invalidate(orderDeliveryOptionsProvider(widget.orderId));
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final async = ref.watch(orderDeliveryOptionsProvider(widget.orderId));
    final options = async.valueOrNull;
    final choice = _touched ? _choice : options?.initialChoice;
    final title =
        widget.choosing ? 'Choose a delivery time' : 'Change delivery time';

    Widget body;
    if (options == null && async.isLoading) {
      body = const Padding(
        padding: EdgeInsets.all(32),
        child: Center(child: AppLoader()),
      );
    } else if (options == null) {
      body = Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Column(
          children: [
            Icon(Icons.cloud_off_rounded, color: c.textSecondary, size: 36),
            const SizedBox(height: 8),
            Text(
              'Couldn\u2019t load delivery times',
              style: AppTextStyles.body.copyWith(color: c.textSecondary),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed:
                  () => ref.invalidate(
                    orderDeliveryOptionsProvider(widget.orderId),
                  ),
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Retry'),
            ),
          ],
        ),
      );
    } else if (!options.canChange) {
      body = Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Text(
          options.reason ?? 'The delivery time can\u2019t be changed now.',
          style: AppTextStyles.body.copyWith(color: c.textSecondary),
        ),
      );
    } else {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DeliverySlotPicker(
            options: options,
            selected: choice,
            onChanged:
                (v) => setState(() {
                  _choice = v;
                  _touched = true;
                  _error = null;
                }),
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(
              _error!,
              style: const TextStyle(color: AppColors.red, fontSize: 13),
            ),
          ],
        ],
      );
    }

    final canSave =
        options != null &&
        options.canChange &&
        options.hasChoices &&
        choice != null &&
        !_saving;
    return _SheetFrame(
      title: title,
      subtitle:
          options?.canChange == false
              ? null
              : 'Pick when you\u2019d like your clothes back.',
      body: body,
      footer:
          options != null && options.canChange && options.hasChoices
              ? SizedBox(
                width: double.infinity,
                child: PezvoButton(
                  label: 'Save delivery time',
                  isLoading: _saving,
                  onPressed: canSave ? () => _save(choice) : null,
                ),
              )
              : null,
    );
  }
}
