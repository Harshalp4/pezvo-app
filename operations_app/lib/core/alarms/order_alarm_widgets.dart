// TEST chip, "Alarm off · by X · reason" line, and the "Stop alarm for this
// order" sheet (only for logins with alarms.stop_order; the server checks
// the permission again).

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:pezvo_operations/core/alarms/order_alarm.dart';
import 'package:pezvo_operations/core/constants/api_constants.dart';
import 'package:pezvo_operations/core/network/dio_client.dart';
import 'package:pezvo_operations/core/services/urgent_alarm_service.dart';
import 'package:pezvo_operations/features/auth/presentation/providers/auth_provider.dart';

const _grey = Color(0xFF4B5563);
const _greyBorder = Color(0xFF9CA3AF);
const _greyFill = Color(0xFFF3F4F6);

/// Grey "TEST" chip with a dashed border.
class OrderTestChip extends StatelessWidget {
  final bool onDark;
  const OrderTestChip({super.key, this.onDark = false});

  @override
  Widget build(BuildContext context) {
    final color = onDark ? Colors.white70 : _grey;
    return Semantics(
      label: 'Test order',
      excludeSemantics: true,
      child: CustomPaint(
        painter: _DashedBorderPainter(color: onDark ? Colors.white54 : _greyBorder),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: onDark ? Colors.white.withValues(alpha: 0.08) : _greyFill,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text('TEST',
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.6, color: color)),
        ),
      ),
    );
  }
}

class _DashedBorderPainter extends CustomPainter {
  final Color color;
  _DashedBorderPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    final rrect = RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(size.height / 2));
    final path = Path()..addRRect(rrect);
    for (final metric in path.computeMetrics()) {
      var d = 0.0;
      while (d < metric.length) {
        canvas.drawPath(metric.extractPath(d, d + 4), paint);
        d += 7;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedBorderPainter old) => old.color != color;
}

/// TEST chip and/or "Alarm off · by Ravi · testing" line. Nothing for a
/// normal order.
class OrderAlarmTagsRow extends StatelessWidget {
  final OrderAlarmTags tags;
  final bool onDark;
  const OrderAlarmTagsRow({super.key, required this.tags, this.onDark = false});

  @override
  Widget build(BuildContext context) {
    final note = tags.note;
    if (!tags.isTest && note == null) return const SizedBox.shrink();
    final color = onDark ? Colors.white70 : _grey;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Wrap(
        spacing: 8,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (tags.isTest) OrderTestChip(onDark: onDark),
          if (note != null)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(tags.isOff ? Icons.notifications_off_outlined : Icons.volume_off_outlined, size: 14, color: color),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(note,
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: color),
                      overflow: TextOverflow.ellipsis),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

/// Choice from the sheet: Silent or Off (+ optional reason).
class StopAlarmChoice {
  final String mode; // 'Silent' | 'Off' | 'Normal'
  final String? reason;
  const StopAlarmChoice(this.mode, this.reason);
}

/// Asks Silent / Off (or back to Normal) and an optional reason.
Future<StopAlarmChoice?> askStopOrderAlarm(BuildContext context, {String? orderNumber, String current = 'Normal'}) {
  return showModalBottomSheet<StopAlarmChoice>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: Colors.white,
    builder: (ctx) => _StopAlarmSheet(orderNumber: orderNumber, current: current),
  );
}

class _StopAlarmSheet extends StatefulWidget {
  final String? orderNumber;
  final String current;
  const _StopAlarmSheet({this.orderNumber, required this.current});

  @override
  State<_StopAlarmSheet> createState() => _StopAlarmSheetState();
}

class _StopAlarmSheetState extends State<_StopAlarmSheet> {
  late String _mode = widget.current == 'Normal' ? 'Silent' : widget.current;
  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Widget _option(String mode, String title, String sub, IconData icon) => RadioListTile<String>(
        key: ValueKey('alarm-option-$mode'),
        value: mode,
        secondary: Icon(icon),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(sub),
      );

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
                child: Text(
                  widget.orderNumber == null ? 'Stop alarm for this order' : 'Stop alarm for #${widget.orderNumber}',
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                ),
              ),
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text('For every ops phone. The order stays in the job lists.',
                    style: TextStyle(color: _grey)),
              ),
              RadioGroup<String>(
                groupValue: _mode,
                onChanged: (v) => setState(() => _mode = v ?? _mode),
                child: Column(
                  children: [
                    _option('Silent', 'Silent', 'Show the alert, never ring', Icons.volume_off_outlined),
                    _option('Off', 'Off', 'No alert at all for this order', Icons.notifications_off_outlined),
                    if (widget.current != 'Normal')
                      _option('Normal', 'Ring again', 'Back to the usual alarm', Icons.notifications_active_outlined),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                child: TextField(
                  controller: _reason,
                  maxLength: 200,
                  decoration: const InputDecoration(
                    labelText: 'Reason (optional)',
                    hintText: 'e.g. testing the app',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
                child: FilledButton(
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                  onPressed: () => Navigator.of(context).pop(
                    StopAlarmChoice(_mode, _reason.text.trim().isEmpty ? null : _reason.text.trim()),
                  ),
                  child: Text(_mode == 'Normal' ? 'Ring again' : 'Save'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Saves the order's alarm on the server. Returns the new tags, or throws a
/// readable message.
Future<OrderAlarmTags> saveOrderAlarm(WidgetRef ref, String orderId, StopAlarmChoice choice,
    {OrderAlarmTags current = OrderAlarmTags.none}) async {
  try {
    final res = await ref.read(dioClientProvider).put(
          ApiConstants.orderAlarm(orderId),
          data: {'mode': choice.mode, 'reason': choice.reason},
        );
    final data = res.data is Map ? res.data['data'] : null;
    if (data is Map) {
      return current.copyWith(
        alarmMode: data['alarmMode']?.toString(),
        changedBy: data['changedBy']?.toString(),
        reason: data['reason']?.toString() ?? '',
        isTest: data['isTest'] == true,
      );
    }
    return current.copyWith(alarmMode: choice.mode, reason: choice.reason ?? '');
  } on DioException catch (e) {
    final body = e.response?.data;
    final msg = body is Map ? body['message']?.toString() : null;
    if (e.response?.statusCode == 403) throw msg ?? "You don't have permission to stop alarms.";
    throw msg ?? 'Could not save. Check the internet and try again.';
  }
}

/// Full flow: ask, save, stop any ringing, show a snack. Returns the new
/// tags, or null when cancelled / failed.
Future<OrderAlarmTags?> stopOrderAlarmFlow(BuildContext context, WidgetRef ref,
    {required String orderId, String? orderNumber, OrderAlarmTags current = OrderAlarmTags.none}) async {
  final choice = await askStopOrderAlarm(context, orderNumber: orderNumber, current: current.alarmMode);
  if (choice == null || !context.mounted) return null;
  final messenger = ScaffoldMessenger.maybeOf(context);
  try {
    final tags = await saveOrderAlarm(ref, orderId, choice, current: current);
    if (choice.mode != 'Normal') UrgentAlarmService.instance.stop();
    messenger?.showSnackBar(SnackBar(
      content: Text(choice.mode == 'Normal'
          ? 'Alarm is back on for this order.'
          : choice.mode == 'Off'
              ? 'Alarm off for this order.'
              : 'This order is silent now.'),
    ));
    return tags;
  } catch (e) {
    messenger?.showSnackBar(SnackBar(content: Text(e.toString())));
    return null;
  }
}

/// "Stop alarm for this order" button — shown only to logins with
/// alarms.stop_order.
class StopOrderAlarmButton extends ConsumerWidget {
  final String orderId;
  final String? orderNumber;
  final OrderAlarmTags current;
  final ValueChanged<OrderAlarmTags>? onChanged;
  final bool onDark;

  const StopOrderAlarmButton({
    super.key,
    required this.orderId,
    this.orderNumber,
    this.current = OrderAlarmTags.none,
    this.onChanged,
    this.onDark = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final can = ref.watch(authProvider.select((a) => a.canStopOrderAlarm));
    if (!can || orderId.isEmpty) return const SizedBox.shrink();
    final label = current.alarmMode == 'Normal' ? 'Stop alarm for this order' : 'Change alarm for this order';
    return OutlinedButton.icon(
      key: const ValueKey('stop-order-alarm'),
      style: OutlinedButton.styleFrom(
        foregroundColor: onDark ? Colors.white : _grey,
        side: BorderSide(color: onDark ? Colors.white38 : _greyBorder),
        minimumSize: const Size(44, 48),
      ),
      onPressed: () async {
        final tags = await stopOrderAlarmFlow(context, ref, orderId: orderId, orderNumber: orderNumber, current: current);
        if (tags != null) onChanged?.call(tags);
      },
      icon: const Icon(Icons.notifications_off_outlined),
      label: Text(label),
    );
  }
}
