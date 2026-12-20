// "Next step" bottom sheet for a shop order: shows the ONE thing to do next
// and does it on a single confirm tap. Used by the shop board cards and the
// Scan tab so both behave the same way.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:pezvo_operations/core/network/api_response.dart';
import 'package:pezvo_operations/core/widgets/pezvo_ui.dart';
import 'package:pezvo_operations/features/facility/data/facility_repository.dart';
import 'package:pezvo_operations/features/facility/domain/shop_flow.dart';
import 'package:pezvo_operations/features/facility/presentation/providers/facility_provider.dart';
import 'package:pezvo_operations/features/facility/presentation/screens/pack_check_screen.dart';
import 'package:pezvo_operations/features/facility/presentation/widgets/delivery_time_sheet.dart';
import 'package:pezvo_operations/features/garments/domain/garment_check.dart';

class ShopSheetOrder {
  final String id;
  final String orderNumber;
  final String customerName;
  final String wireStatus;

  /// False only for orders still on their way to the shop.
  final bool handedOver;
  final bool garmentTrackingEnabled;
  final int garmentCount;
  final DateTime? promisedBy;

  const ShopSheetOrder({
    required this.id,
    required this.orderNumber,
    required this.customerName,
    required this.wireStatus,
    this.handedOver = true,
    this.garmentTrackingEnabled = false,
    this.garmentCount = 0,
    this.promisedBy,
  });
}

Future<void> showShopActionSheet(BuildContext context, ShopSheetOrder order) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: PezvoTokens.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) => _ShopActionSheet(order: order, router: GoRouter.of(context)),
  );
}

class _ShopActionSheet extends ConsumerStatefulWidget {
  final ShopSheetOrder order;
  final GoRouter router;
  const _ShopActionSheet({required this.order, required this.router});

  @override
  ConsumerState<_ShopActionSheet> createState() => _ShopActionSheetState();
}

class _ShopActionSheetState extends ConsumerState<_ShopActionSheet> {
  bool _busy = false;
  String? _error;

  ShopSheetOrder get o => widget.order;

  void _go(String location, {Object? extra}) {
    Navigator.of(context).pop();
    widget.router.push(location, extra: extra);
  }

  Future<void> _run(ShopAction action) async {
    switch (action.kind) {
      case ShopActionKind.checkIn:
        _go('/facility/order/${o.id}/intake');
        return;
      case ShopActionKind.dispatch:
        _go('/facility/order/${o.id}/dispatch', extra: o.orderNumber);
        return;
      case ShopActionKind.none:
        return;
      case ShopActionKind.advance:
        break;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    final toReady = action.targetStatus == 'Ready';
    if (toReady) {
      // Tagged order: scan every tag into the bag first (Pack check), which
      // then marks it Ready itself.
      final pack = await packCheckNeeded(ref, o.id);
      if (!mounted) return;
      if (pack != null) {
        _go('/facility/order/${o.id}/pack', extra: pack);
        return;
      }
    }
    try {
      await ref
          .read(facilityRepositoryProvider)
          .updateStatus(o.id, action.targetStatus!);
      ref.read(facilityOrdersProvider.notifier).loadOrders();
      ref.invalidate(facilityStatsProvider);
      ref.invalidate(facilityOrderDetailProvider(o.id));
      if (!mounted) return;
      Navigator.of(context).pop();
      messenger.showSnackBar(
        SnackBar(
          content: Text(
              '#${o.orderNumber} is now ${shopStatusLabel(action.targetStatus!)}.'),
          backgroundColor: PezvoTokens.green,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      final message = apiErrorMessage(e, fallback: '');
      if (toReady && isPackCheckRefusal(message)) {
        _go('/facility/order/${o.id}/pack');
        return;
      }
      setState(() {
        _busy = false;
        _error = apiErrorMessage(e,
            fallback: 'Could not update the order. Check your internet and try again.');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final action = shopNextAction(o.wireStatus, handedOver: o.handedOver);
    final promised = o.promisedBy;
    final now = DateTime.now();
    final late = promised != null &&
        now.isAfter(promised) &&
        o.wireStatus != 'Delivered';
    final showTags = o.garmentTrackingEnabled &&
        o.handedOver &&
        const ['PickedUp', 'InProcess', 'AtFacility', 'Washing', 'Ironing']
            .contains(o.wireStatus);

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '#${o.orderNumber}',
              style: const TextStyle(
                color: PezvoTokens.primary,
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              o.customerName,
              style: const TextStyle(
                color: PezvoTokens.textPrimary,
                fontSize: 20,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              [
                'Now: ${shopStatusLabel(o.wireStatus)}',
                if (o.garmentCount > 0)
                  '${o.garmentCount} ${o.garmentCount == 1 ? 'item' : 'items'}',
              ].join('  ·  '),
              style: const TextStyle(
                  color: PezvoTokens.textSecondary, fontSize: 15),
            ),
            if (promised != null) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: (late ? PezvoTokens.red : PezvoTokens.primary)
                      .withValues(alpha: .07),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    Icon(late ? Icons.warning_amber_rounded : Icons.schedule,
                        size: 20,
                        color: late ? PezvoTokens.red : PezvoTokens.primary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        late
                            ? 'Late by ${shortDuration(now.difference(promised))} · promised ${DateFormat('d MMM, h:mm a').format(promised)}'
                            : 'Promised by ${DateFormat('d MMM, h:mm a').format(promised)}',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: late ? PezvoTokens.red : PezvoTokens.primary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 16),
            Text(
              action.hasAction ? 'Next step' : action.label,
              style: const TextStyle(
                color: PezvoTokens.textPrimary,
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              action.hint,
              style: const TextStyle(
                color: PezvoTokens.textSecondary,
                fontSize: 14,
                height: 1.4,
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: PezvoTokens.red.withValues(alpha: .07),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  _error!,
                  style: const TextStyle(color: PezvoTokens.red, fontSize: 14),
                ),
              ),
            ],
            if (action.hasAction) ...[
              const SizedBox(height: 16),
              SizedBox(
                height: 54,
                child: FilledButton.icon(
                  onPressed: _busy ? null : () => _run(action),
                  style: FilledButton.styleFrom(
                    backgroundColor: action.color,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    textStyle: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  icon: _busy
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.4,
                            color: Colors.white,
                          ),
                        )
                      : Icon(action.icon, size: 22),
                  label: Text(_busy ? 'Saving…' : action.label),
                ),
              ),
            ],
            if (showTags) ...[
              const SizedBox(height: 10),
              SizedBox(
                height: 48,
                child: OutlinedButton.icon(
                  onPressed: () => _go('/facility/order/${o.id}/garments'),
                  icon: const Icon(Icons.qr_code_2, size: 20),
                  label: const Text('Garment tags'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: PezvoTokens.primary,
                    side: const BorderSide(color: PezvoTokens.primary),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
            ],
            if (const {'Ready', 'ReadyForDelivery', 'OutForDelivery'}
                .contains(o.wireStatus)) ...[
              const SizedBox(height: 10),
              SizedBox(
                height: 48,
                child: OutlinedButton.icon(
                  key: const ValueKey('shop-sheet-delivery-time'),
                  onPressed: _busy
                      ? null
                      : () async {
                          final nav = Navigator.of(context);
                          final saved = await showDeliveryTimeSheet(
                            context,
                            orderId: o.id,
                            orderNumber: o.orderNumber,
                          );
                          if (saved && mounted) nav.pop();
                        },
                  icon: const Icon(Icons.local_shipping_outlined, size: 20),
                  label: const Text('Delivery time'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: PezvoTokens.primary,
                    side: const BorderSide(color: PezvoTokens.primary),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 6),
            SizedBox(
              height: 48,
              child: TextButton(
                onPressed: () => _go('/facility/order/${o.id}'),
                style: TextButton.styleFrom(
                  foregroundColor: PezvoTokens.textSecondary,
                  textStyle: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                child: const Text('Open full order'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
