// "Delivery time" bottom sheet: pick a day, then a slot, and save. Staff use
// it after calling the customer. Full / before-ready slots are shown with a
// small note but can still be picked (staff override).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pezvo_operations/core/network/api_response.dart';
import 'package:pezvo_operations/core/widgets/pezvo_ui.dart';
import 'package:pezvo_operations/features/facility/data/facility_repository.dart';
import 'package:pezvo_operations/features/facility/domain/models/delivery_slot_options.dart';
import 'package:pezvo_operations/features/facility/presentation/providers/facility_provider.dart';

/// Opens the sheet. Resolves true when the delivery time was saved/cleared;
/// the order detail and shop board are refreshed before it returns.
Future<bool> showDeliveryTimeSheet(
  BuildContext context, {
  required String orderId,
  String? orderNumber,
}) async {
  final saved = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: PezvoTokens.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) =>
        _DeliveryTimeSheet(orderId: orderId, orderNumber: orderNumber),
  );
  return saved == true;
}

class _DeliveryTimeSheet extends ConsumerStatefulWidget {
  final String orderId;
  final String? orderNumber;
  const _DeliveryTimeSheet({required this.orderId, this.orderNumber});

  @override
  ConsumerState<_DeliveryTimeSheet> createState() => _DeliveryTimeSheetState();
}

class _DeliveryTimeSheetState extends ConsumerState<_DeliveryTimeSheet> {
  DeliverySlotOptions? _options;
  bool _loading = true;
  bool _saving = false;
  String? _error;
  String? _date;
  String? _slotId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final opts = await ref
          .read(facilityRepositoryProvider)
          .getDeliverySlots(widget.orderId);
      if (!mounted) return;
      final init = opts.initialSelection();
      setState(() {
        _options = opts;
        _date = init.date;
        _slotId = init.slotId;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = apiErrorMessage(e, fallback: 'Could not load delivery times');
      });
    }
  }

  Future<void> _save({bool clear = false}) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref.read(facilityRepositoryProvider).setDeliverySlot(
            widget.orderId,
            date: clear ? null : _date,
            slotId: clear ? null : _slotId,
          );
      ref.invalidate(facilityOrderDetailProvider(widget.orderId));
      // Board cards show the delivery time; refresh quietly.
      ref.read(facilityOrdersProvider.notifier).loadOrders();
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = apiErrorMessage(e, fallback: 'Could not save. Try again.');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final opts = _options;
    final day = opts?.dayFor(_date);
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          0,
          20,
          16 + MediaQuery.of(context).viewInsets.bottom,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                widget.orderNumber == null
                    ? 'Delivery time'
                    : 'Delivery time · ${widget.orderNumber}',
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: PezvoTokens.textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'Pick the time the customer agreed to.',
                style: TextStyle(fontSize: 14, color: PezvoTokens.textSecondary),
              ),
              const SizedBox(height: 16),
              if (_loading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 32),
                  child: Center(
                    child: CircularProgressIndicator(color: PezvoTokens.primary),
                  ),
                )
              else if (opts == null)
                _errorBox(onRetry: _load)
              else ...[
                if (!opts.canChange)
                  _note(opts.reason ?? 'Delivery time can\'t be changed now.',
                      PezvoTokens.amber),
                if (opts.days.isEmpty)
                  _note('No delivery slots set up.', PezvoTokens.textSecondary)
                else ...[
                  _label('Day'),
                  SizedBox(
                    height: 44,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      children: [
                        for (final d in opts.days)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ChoiceChip(
                              key: ValueKey('delivery-day-${d.date}'),
                              label: Text(d.label),
                              selected: d.date == _date,
                              onSelected: opts.canChange && !_saving
                                  ? (_) => setState(() {
                                        _date = d.date;
                                        _slotId = null;
                                      })
                                  : null,
                              selectedColor:
                                  PezvoTokens.primary.withValues(alpha: .12),
                              labelStyle: TextStyle(
                                fontWeight: FontWeight.w600,
                                color: d.date == _date
                                    ? PezvoTokens.primary
                                    : PezvoTokens.textPrimary,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  _label('Time'),
                  if (day == null || day.slots.isEmpty)
                    _note('No slots on this day.', PezvoTokens.textSecondary)
                  else
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final s in day.slots) _slotChip(s, opts),
                      ],
                    ),
                ],
                if (_error != null) _errorBox(),
                const SizedBox(height: 20),
                SizedBox(
                  height: 52,
                  child: FilledButton(
                    key: const ValueKey('delivery-time-save'),
                    onPressed: !_saving && opts.canSave(_date, _slotId)
                        ? () => _save()
                        : null,
                    style: FilledButton.styleFrom(
                      backgroundColor: PezvoTokens.primary,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      textStyle: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    child: Text(_saving ? 'Saving…' : 'Save delivery time'),
                  ),
                ),
                if (opts.hasCurrent && opts.canChange)
                  SizedBox(
                    height: 44,
                    child: TextButton(
                      onPressed: _saving ? null : () => _save(clear: true),
                      style: TextButton.styleFrom(
                        foregroundColor: PezvoTokens.textSecondary,
                      ),
                      child: const Text('Remove delivery time'),
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _slotChip(DeliverySlotChoice s, DeliverySlotOptions opts) {
    final selected = s.id == _slotId;
    final note = s.note;
    return InkWell(
      key: ValueKey('delivery-slot-${s.id}'),
      borderRadius: BorderRadius.circular(10),
      onTap: opts.canChange && !_saving
          ? () => setState(() => _slotId = s.id)
          : null,
      child: Container(
        constraints: const BoxConstraints(minWidth: 104, minHeight: 48),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: selected
              ? PezvoTokens.primary.withValues(alpha: .1)
              : PezvoTokens.surface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? PezvoTokens.primary : PezvoTokens.border,
            width: selected ? 2 : 1,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              s.label,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: s.available || selected
                    ? PezvoTokens.textPrimary
                    : PezvoTokens.textSecondary,
              ),
            ),
            if (note != null)
              Text(
                note,
                style: TextStyle(
                  fontSize: 12,
                  color: s.isTooEarly ? PezvoTokens.amber : PezvoTokens.red,
                  fontWeight: FontWeight.w600,
                ),
              )
            else if (s.isEarliest)
              const Text(
                'Earliest',
                style: TextStyle(
                  fontSize: 12,
                  color: PezvoTokens.green,
                  fontWeight: FontWeight.w600,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _label(String t) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(
          t.toUpperCase(),
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.6,
            color: PezvoTokens.textSecondary,
          ),
        ),
      );

  Widget _note(String text, Color color) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Text(text, style: TextStyle(fontSize: 14, color: color)),
      );

  Widget _errorBox({VoidCallback? onRetry}) => Container(
        margin: const EdgeInsets.only(top: 12),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: PezvoTokens.red.withValues(alpha: .07),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                _error ?? 'Something went wrong',
                style: const TextStyle(color: PezvoTokens.red, fontSize: 14),
              ),
            ),
            if (onRetry != null)
              TextButton(onPressed: onRetry, child: const Text('Retry')),
          ],
        ),
      );
}
