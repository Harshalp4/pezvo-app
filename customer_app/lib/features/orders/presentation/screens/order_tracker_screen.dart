import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:pezvo_app/core/widgets/loading_overlay.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:pezvo_app/core/constants/app_colors.dart';
import 'package:pezvo_app/core/constants/app_text_styles.dart';
import 'package:pezvo_app/core/network/token_storage.dart';
import 'package:pezvo_app/core/services/signalr_service.dart';
import 'package:pezvo_app/features/orders/data/orders_repository.dart';
import 'package:pezvo_app/features/orders/domain/models/order_detail_model.dart';
import 'package:pezvo_app/features/orders/presentation/providers/order_provider.dart';
import 'package:pezvo_app/core/theme/app_color_scheme.dart';
import 'package:pezvo_app/features/orders/presentation/widgets/operational_otp_banner.dart';
import '../../../offers/presentation/widgets/next_order_card.dart';
import '../../../offers/presentation/widgets/offer_ribbon_bar.dart';

class OrderTrackerScreen extends ConsumerStatefulWidget {
  final String orderId;

  const OrderTrackerScreen({super.key, required this.orderId});

  @override
  ConsumerState<OrderTrackerScreen> createState() => _OrderTrackerScreenState();
}

class _OrderTrackerScreenState extends ConsumerState<OrderTrackerScreen> {
  bool _isCancelling = false;
  SignalRService? _signalRService;

  @override
  void initState() {
    super.initState();
    // Advertise which order is on screen so the app-wide realtime listener can
    // refresh this detail on payload-less events (reconnect / app foreground).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref.read(activeOrderIdProvider.notifier).state = widget.orderId;
      }
    });
    _connectRealtimeUpdates();
  }

  Future<void> _connectRealtimeUpdates() async {
    final token = await TokenStorage().read('access_token');
    if (token == null || !mounted) return;
    final signalR = ref.read(signalRServiceProvider);
    _signalRService = signalR;
    await signalR.connect(token);
    if (!mounted) return;
    signalR.onOrderUpdated(_onOrderUpdated);
  }

  void _onOrderUpdated(Map<String, dynamic> payload) {
    if (!mounted) return;
    final updatedOrderId =
        payload['orderId']?.toString() ?? payload['OrderId']?.toString();
    if (updatedOrderId != null && updatedOrderId != widget.orderId) return;
    ref.invalidate(orderDetailProvider(widget.orderId));
    ref.read(ordersListProvider.notifier).reloadQuietly();

    // The backend fires OrderUpdated for many transitions (item/bill recalc,
    // reschedule, cancellation, facility stage changes). Only the item/bill
    // recalc carries an `itemCount`/`isAwaitingCount` payload with no
    // transition `status`; everything else sends a `status` (e.g. "Cancelled"
    // for a cancel, "Pending" for a reschedule). Match the message to the
    // event so we don't mislabel a cancellation as a bill update — for
    // non-bill events we just refresh silently (or show a fitting message).
    final status =
        (payload['status'] ?? payload['Status'])?.toString().toLowerCase();
    final isBillUpdate =
        status == null &&
        (payload.containsKey('itemCount') ||
            payload.containsKey('ItemCount') ||
            payload.containsKey('isAwaitingCount') ||
            payload.containsKey('IsAwaitingCount'));

    String? message;
    if (isBillUpdate) {
      message = 'Rider confirmed your items and updated the bill.';
    } else if (status == 'cancelled') {
      message = 'This order has been cancelled.';
    }
    // Other transitions (reschedule, facility stage, etc.) refresh silently.

    if (message == null) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: context.colors.primary),
    );
  }

  @override
  void dispose() {
    _signalRService?.removeOrderUpdatedListener(_onOrderUpdated);
    // Only clear if we're still the advertised order (a newly-pushed screen
    // may already have claimed it).
    final notifier = ref.read(activeOrderIdProvider.notifier);
    if (notifier.state == widget.orderId) notifier.state = null;
    super.dispose();
  }

  // Statuses that still allow customer-side edits. Duplicated here only so we
  // can hide the buttons; the server is the authority.
  //
  // Add-items is allowed until the rider actually starts the pickup, so it
  // stays available through RiderAssigned. Cancellation, however, is refused
  // by the backend (OrderService.cs) the moment a rider is assigned — it only
  // succeeds at Pending/Confirmed — so it must NOT be offered at
  // RiderAssigned or the user hits a doomed action. We therefore split the two
  // gates rather than share one flag.
  bool _canAddItems(String status) {
    final s = status.toLowerCase();
    return s == 'pending' || s == 'confirmed' || s == 'riderassigned';
  }

  bool _canCancel(String status) {
    final s = status.toLowerCase();
    return s == 'pending' || s == 'confirmed';
  }

  @override
  Widget build(BuildContext context) {
    final orderAsync = ref.watch(orderDetailProvider(widget.orderId));

    return Scaffold(
      backgroundColor: context.colors.background,
      appBar: orderAsync.when(
        loading: () => _buildAppBar('Track Order', ''),
        error: (_, __) => _buildAppBar('Track Order', ''),
        data:
            (order) => _buildAppBar(
              'Track Order',
              order.orderNumber,
              canAddItems: _canAddItems(order.status) && !_isCancelling,
              canCancel: _canCancel(order.status) && !_isCancelling,
            ),
      ),
      body: orderAsync.when(
        loading:
            () =>
                const Center(child: AppLoader(message: 'Loading your order…')),
        error:
            (e, _) => Center(
              child: Text(
                'Failed to load order',
                style: AppTextStyles.body.copyWith(
                  color: context.colors.textSecondary,
                ),
              ),
            ),
        data: (order) => _TrackerContent(order: order),
      ),
    );
  }

  AppBar _buildAppBar(
    String title,
    String orderNumber, {
    bool canAddItems = false,
    bool canCancel = false,
  }) {
    final editable = canAddItems || canCancel;
    return AppBar(
      backgroundColor: context.colors.surface,
      elevation: 0,
      leading: Builder(
        builder:
            (context) => IconButton(
              icon: Icon(
                Icons.arrow_back_ios_new_rounded,
                color: context.colors.textPrimary,
                size: 20,
              ),
              onPressed:
                  () => context.canPop() ? context.pop() : context.go('/home'),
            ),
      ),
      title: Text(title, style: AppTextStyles.heading3),
      titleSpacing: 0,
      actions: [
        IconButton(
          tooltip: 'Home',
          icon: Icon(
            Icons.home_outlined,
            color: context.colors.textPrimary,
            size: 22,
          ),
          onPressed: () => context.go('/home'),
        ),
        if (orderNumber.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: Center(
              child: Text(
                orderNumber,
                style: AppTextStyles.bodySmall.copyWith(
                  color: context.colors.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        if (editable)
          PopupMenuButton<String>(
            icon: Icon(
              Icons.more_vert_rounded,
              color: context.colors.textPrimary,
            ),
            onSelected: (v) {
              if (v == 'add_items') {
                context.push('/order/${widget.orderId}/add-items');
              } else if (v == 'cancel') {
                _confirmAndCancel();
              }
            },
            itemBuilder:
                (_) => [
                  if (canAddItems)
                    PopupMenuItem(
                      value: 'add_items',
                      child: Row(
                        children: [
                          Icon(
                            Icons.add,
                            size: 18,
                            color: context.colors.primary,
                          ),
                          SizedBox(width: 10),
                          Text('Add items'),
                        ],
                      ),
                    ),
                  if (canCancel)
                    PopupMenuItem(
                      value: 'cancel',
                      child: Row(
                        children: [
                          Icon(
                            Icons.cancel_outlined,
                            size: 18,
                            color: AppColors.red,
                          ),
                          SizedBox(width: 10),
                          Text(
                            'Cancel order',
                            style: TextStyle(color: AppColors.red),
                          ),
                        ],
                      ),
                    ),
                ],
          ),
      ],
    );
  }

  Future<void> _confirmAndCancel() async {
    final reasonController = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder:
          (ctx) => AlertDialog(
            backgroundColor: context.colors.surface,
            title: const Text('Cancel order?', style: AppTextStyles.heading3),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  "You won't be charged. Cancellation is only possible before "
                  "a rider is dispatched.",
                  style: AppTextStyles.body.copyWith(
                    color: context.colors.textSecondary,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: reasonController,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    hintText: 'Reason (optional)',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Keep order'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text(
                  'Cancel order',
                  style: TextStyle(color: AppColors.red),
                ),
              ),
            ],
          ),
    );

    if (ok != true || !mounted) return;
    setState(() => _isCancelling = true);
    try {
      await ref
          .read(ordersRepositoryProvider)
          .cancelOrder(
            orderId: widget.orderId,
            reason:
                reasonController.text.trim().isEmpty
                    ? null
                    : reasonController.text.trim(),
          );
      if (!mounted) return;
      ref.invalidate(orderDetailProvider(widget.orderId));
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Order cancelled'),
          backgroundColor: AppColors.green,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to cancel: $e'),
          backgroundColor: AppColors.red,
        ),
      );
    } finally {
      if (mounted) setState(() => _isCancelling = false);
    }
  }
}

class _TrackerContent extends StatelessWidget {
  final OrderDetailModel order;

  const _TrackerContent({required this.order});

  // Timeline steps (matches the real backend flow — there is no separate
  // "Confirmed" stage; orders go Pending → RiderAssigned → PickupInProgress
  // → PickedUp → ...):
  //   0 Order placed    1 Rider assigned    2 Picked up    3 At facility
  //   4 Processing      5 Out for delivery  6 Delivered
  //
  // The backend returns OrderStatus ("PickedUp", "InProcess", "ReadyForDelivery",
  // "OutForDelivery", "Delivered") alongside a FacilityStage sub-bucket
  // ("AtFacility" / "Washing" / "Ironing" / "Ready"). OrderDetailModel.effectiveStatus
  // flattens those so "InProcess" expands into the actual facility sub-stage
  // we need here. We also accept the legacy snake_case and PascalCase spellings
  // so older cached responses and the rider/facility apps stay in sync.
  // "Confirmed" is never set in the real flow but is kept mapping to the
  // placed/first step for tolerance if it ever appears.
  int get _currentStep {
    switch (order.effectiveStatus) {
      case 'pending':
      case 'confirmed':
        return 0;
      case 'riderassigned':
      case 'rider_assigned':
      case 'pickupinprogress':
        return 1;
      case 'picked_up':
      case 'pickedup':
        return 2;
      case 'at_facility':
      case 'atfacility':
        return 3;
      case 'washing':
      case 'ironing':
      case 'processing':
      case 'inprocess':
      case 'in_process':
        return 4;
      case 'ready':
      case 'readyfordelivery':
      case 'ready_for_delivery':
        // "Ready" is the transitional state between Processing done and the
        // rider actually picking up the bag for delivery — treat it as the
        // tail of Processing (keeps "Out for delivery" unticked until a
        // delivery rider is on the road).
        return 4;
      case 'out_for_delivery':
      case 'outfordelivery':
        return 5;
      case 'delivered':
        return 6;
      default:
        return -1;
    }
  }

  @override
  Widget build(BuildContext context) {
    final currentStep = _currentStep;
    final rider = order.assignments.where((a) => a.role == 'rider').firstOrNull;
    final isCancelled = order.effectiveStatus == 'cancelled';

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Offer ribbon only when an admin put one on `orders`; never a
          // discount on this running order (applies to the next booking).
          const OfferRibbonBar(
            screen: 'orders',
            forceStyle: 'teal',
            navigateOnApply: false,
            margin: EdgeInsets.fromLTRB(16, 12, 16, 0),
          ),
          // Cancelled orders have no live timeline; surface an explicit banner
          // so the generic "Pickup scheduled" fallback copy below doesn't
          // mislead. (The status card still renders for layout consistency.)
          if (isCancelled)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: AppColors.red.withOpacity(0.1),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.red.withOpacity(0.3)),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.cancel_outlined,
                    color: AppColors.red,
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Order cancelled',
                      style: AppTextStyles.body.copyWith(
                        color: AppColors.red,
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          // Pickup OTP banner. Driven purely off the field the backend
          // returns: it stays visible for as long as a non-empty pickupOtp
          // comes back (RiderAssigned / PickupInProgress, until PickedUp),
          // so it can't vanish mid-doorstep when the status advances.
          if (order.pickupOtp != null && order.pickupOtp!.isNotEmpty)
            OperationalOtpBanner(
              otp: order.pickupOtp!,
              title: 'SHOW THIS PICKUP CODE TO THE RIDER',
              help:
                  'Your rider enters this code after you approve the final item count.',
            ),
          if (order.deliveryOtp != null && order.deliveryOtp!.isNotEmpty)
            OperationalOtpBanner(
              otp: order.deliveryOtp!,
              title: 'SHOW THIS DELIVERY CODE TO THE RIDER',
              help:
                  'Your rider enters this code after handing the order back to you.',
            ),
          _ConfirmedItemsCard(order: order),
          // Status card. (A live rider-location map is intentionally omitted
          // for v1 — it would require a paid Maps API. This card shows the
          // customer exactly where their order is using data we already have.)
          Builder(
            builder: (context) {
              final riderName = rider?.agentName;
              final (IconData icon, String message) = switch (currentStep) {
                1 => (
                  Icons.two_wheeler_outlined,
                  riderName != null
                      ? '$riderName will collect your items during your selected slot.'
                      : 'A rider has been assigned and will arrive during your selected slot.',
                ),
                2 => (
                  Icons.local_shipping_outlined,
                  riderName != null
                      ? '$riderName has collected your items and is heading to our facility.'
                      : 'Your items have been collected and are heading to our facility.',
                ),
                3 => (
                  Icons.store_mall_directory_outlined,
                  'Your items have arrived at our facility and are being sorted.',
                ),
                4 => (
                  Icons.local_laundry_service_outlined,
                  'Our team is cleaning your order with care.',
                ),
                5 => (
                  Icons.directions_bike_outlined,
                  riderName != null
                      ? '$riderName is on the way to deliver your order.'
                      : 'Your order is out for delivery.',
                ),
                6 => (
                  Icons.check_circle_outline,
                  'Your order has been delivered. Thank you!',
                ),
                _ => (
                  Icons.schedule_outlined,
                  'Pickup scheduled. Your rider will arrive during your selected slot.',
                ),
              };
              final inTransit = currentStep == 2 || currentStep == 5;
              return Container(
                margin: const EdgeInsets.all(16),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: context.colors.surfaceLight,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: context.colors.border, width: 0.5),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(icon, color: context.colors.primary, size: 28),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  order.statusLabel,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 15,
                                    color: context.colors.textPrimary,
                                  ),
                                ),
                              ),
                              if (inTransit) ...[
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.green,
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: const Text(
                                    'LIVE',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 9,
                                      fontWeight: FontWeight.bold,
                                      letterSpacing: 1.0,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            message,
                            style: TextStyle(
                              color: context.colors.textSecondary,
                              fontSize: 13,
                              height: 1.4,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          ),

          // Pickup photos
          if (order.pickupPhotoUrls.isNotEmpty)
            _PickupPhotosSection(
              photoUrls: order.pickupPhotoUrls,
              orderId: order.id,
              agentName: rider?.agentName ?? 'Rider',
              itemCount: order.totalItemCount,
            ),

          // Timeline
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: _Timeline(currentStep: currentStep, order: order),
          ),
          const SizedBox(height: 16),

          // Rider card
          if (rider != null) _RiderCard(assignment: rider),

          // Dashed "NEXT ORDER" card for `order_card` ribbons.
          const NextOrderCard(margin: EdgeInsets.fromLTRB(16, 16, 16, 0)),

          const SizedBox(height: 24),
        ],
      ),
    );
  }
}

class _ConfirmedItemsCard extends StatelessWidget {
  final OrderDetailModel order;

  const _ConfirmedItemsCard({required this.order});

  @override
  Widget build(BuildContext context) {
    final awaitingItems = order.isAwaitingCount && order.items.isEmpty;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: context.colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                awaitingItems
                    ? Icons.pending_actions_outlined
                    : Icons.inventory_2_outlined,
                color: context.colors.primary,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  awaitingItems
                      ? 'Items will be confirmed at pickup'
                      : 'Confirmed items',
                  style: AppTextStyles.body.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (!awaitingItems)
                Text(
                  '${order.totalItemCount} items',
                  style: AppTextStyles.bodySmall.copyWith(
                    color: context.colors.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
            ],
          ),
          if (awaitingItems) ...[
            const SizedBox(height: 6),
            Text(
              'Your rider will verify the garments with you. The final item list and bill will appear here instantly.',
              style: AppTextStyles.bodySmall.copyWith(
                color: context.colors.textSecondary,
              ),
            ),
          ] else ...[
            const SizedBox(height: 12),
            ...order.items.map(
              (item) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        [
                          item.garmentTypeName.isEmpty
                              ? item.serviceName
                              : item.garmentTypeName,
                          if (item.treatmentName != null) item.treatmentName!,
                        ].join(' · '),
                        style: AppTextStyles.bodySmall.copyWith(
                          color: context.colors.textSecondary,
                        ),
                      ),
                    ),
                    Text(
                      '${item.quantity} × ₹${item.pricePerPiece.toStringAsFixed(0)}',
                      style: AppTextStyles.bodySmall.copyWith(
                        color: context.colors.textPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Divider(color: context.colors.border),
            Row(
              children: [
                Text(
                  'Updated total',
                  style: AppTextStyles.body.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Spacer(),
                Text(
                  '₹${order.totalAmount.toStringAsFixed(0)}',
                  style: AppTextStyles.heading3.copyWith(
                    color: context.colors.primary,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _PickupPhotosSection extends StatelessWidget {
  final List<String> photoUrls;
  final String orderId;
  final String agentName;
  final int itemCount;

  const _PickupPhotosSection({
    required this.photoUrls,
    required this.orderId,
    required this.agentName,
    required this.itemCount,
  });

  @override
  Widget build(BuildContext context) {
    final displayPhotos = photoUrls.take(4).toList();
    final remaining = photoUrls.length - displayPhotos.length;

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: context.colors.border, width: 0.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Pickup photos · $agentName collected $itemCount items',
            style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              ...displayPhotos.map(
                (url) => Container(
                  margin: const EdgeInsets.only(right: 8),
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    color: context.colors.surfaceLight,
                    borderRadius: BorderRadius.circular(8),
                    image: DecorationImage(
                      image: NetworkImage(url),
                      fit: BoxFit.cover,
                    ),
                  ),
                ),
              ),
              if (remaining > 0)
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    color: context.colors.surfaceLight,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Center(
                    child: Text(
                      '+$remaining',
                      style: AppTextStyles.body.copyWith(
                        fontWeight: FontWeight.w600,
                        color: context.colors.textSecondary,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          GestureDetector(
            onTap:
                () => context.push('/order/$orderId/photos', extra: photoUrls),
            child: Text(
              'View all photos →',
              style: AppTextStyles.body.copyWith(
                color: context.colors.brandBlue,
                fontWeight: FontWeight.w600,
                fontSize: 13,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Timeline extends StatelessWidget {
  final int currentStep;
  final OrderDetailModel order;

  const _Timeline({required this.currentStep, required this.order});

  @override
  Widget build(BuildContext context) {
    // Choose a descriptive line for "Processing" based on the exact facility
    // sub-stage the backend returned, so the customer sees washing/ironing/
    // ready rather than a generic "in progress" copy.
    String processingSubtitle() {
      final stage = order.facilityStage?.toLowerCase();
      if (currentStep > 4 ||
          order.effectiveStatus == 'delivered' ||
          order.effectiveStatus == 'outfordelivery' ||
          order.effectiveStatus == 'out_for_delivery') {
        return order.readyAt != null
            ? 'Ready · ${_formatTime(order.readyAt!)}'
            : 'Completed';
      }
      if (currentStep < 4) return 'Pending';
      switch (stage) {
        case 'washing':
          return 'Washing in progress';
        case 'ironing':
          return 'Ironing in progress';
        case 'ready':
          return order.readyAt != null
              ? 'Ready · ${_formatTime(order.readyAt!)}'
              : 'Ready for delivery';
        default:
          return 'In progress · your items are being serviced';
      }
    }

    final riderName =
        order.assignments
            .where((a) => a.role == 'rider')
            .firstOrNull
            ?.agentName;

    final steps = [
      // The order exists, so "placed" is always done. Pending (and the
      // legacy "Confirmed", if it ever appears) both land on this step.
      _TimelineStep(
        label: 'Order placed',
        subtitle: _formatTime(order.createdAt),
        isCompleted: true,
        isActive: currentStep == 0,
      ),
      _TimelineStep(
        label: 'Rider assigned',
        subtitle:
            currentStep >= 1
                ? (riderName != null
                    ? '$riderName will pick up your order'
                    : 'A rider has been assigned')
                : 'Pending',
        isCompleted: currentStep >= 1,
        isActive: currentStep == 1,
      ),
      _TimelineStep(
        label: 'Picked up',
        subtitle:
            order.pickedUpAt != null
                ? '${_formatTime(order.pickedUpAt!)} · ${riderName ?? 'Rider'} collected ${order.totalItemCount} items'
                : 'Waiting for pickup',
        isCompleted: currentStep >= 2,
        isActive: currentStep == 2,
      ),
      _TimelineStep(
        label: 'At facility',
        subtitle:
            currentStep >= 3
                // The shop finished intake: "We received your 7 garments".
                ? (order.garmentsReceivedAt != null
                    ? '${(order.garmentsReceivedCount ?? 0) > 0 ? 'We received your ${order.garmentsReceivedCount} garment${order.garmentsReceivedCount == 1 ? '' : 's'}' : 'We received your garments'} · ${_formatTime(order.garmentsReceivedAt!)}'
                    : order.facilityReceivedAt != null
                    ? 'Received · ${_formatTime(order.facilityReceivedAt!)}'
                    : 'Received at facility')
                : 'Pending',
        isCompleted: currentStep >= 3,
        isActive: currentStep == 3,
      ),
      _TimelineStep(
        label: 'Processing',
        subtitle: processingSubtitle(),
        isCompleted: currentStep > 4,
        isActive: currentStep == 4,
        isPulsing: currentStep == 4,
      ),
      _TimelineStep(
        label: 'Out for delivery',
        subtitle:
            currentStep >= 5
                ? (order.outForDeliveryAt != null
                    ? 'On the way · ${_formatTime(order.outForDeliveryAt!)}'
                    : 'On the way')
                : order.deliveryDisplay != null
                ? 'Delivery ${order.deliveryDisplay}'
                : 'Pending',
        isCompleted: currentStep >= 5,
        isActive: currentStep == 5,
      ),
      _TimelineStep(
        label: 'Delivered',
        subtitle:
            currentStep >= 6 && order.deliveredAt != null
                ? _formatTime(order.deliveredAt!)
                : 'Pending',
        isCompleted: currentStep >= 6,
        isActive: currentStep == 6,
      ),
    ];

    return Column(
      children: List.generate(steps.length, (index) {
        final step = steps[index];
        final isLast = index == steps.length - 1;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Circle + line column
            Column(
              children: [
                _StepCircle(
                  isCompleted: step.isCompleted,
                  isActive: step.isActive,
                  isPulsing: step.isPulsing,
                ),
                if (!isLast)
                  Container(
                    width: 2,
                    height: 44,
                    color:
                        step.isCompleted
                            ? AppColors.green
                            : context.colors.border,
                  ),
              ],
            ),
            const SizedBox(width: 14),
            // Content
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 2),
                    Text(
                      step.label,
                      style: AppTextStyles.body.copyWith(
                        fontWeight: FontWeight.w600,
                        color:
                            step.isCompleted || step.isActive
                                ? context.colors.textPrimary
                                : context.colors.textSecondary,
                      ),
                    ),
                    Text(
                      step.subtitle,
                      style: AppTextStyles.bodySmall.copyWith(
                        color:
                            step.isActive
                                ? context.colors.primary
                                : context.colors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 4),
                  ],
                ),
              ),
            ),
          ],
        );
      }),
    );
  }

  static String _formatTime(DateTime dt) {
    // Server timestamps are UTC; convert to the device's local time (e.g. IST)
    // before displaying, otherwise the timeline shows times 5.5h in the past.
    final local = dt.toLocal();
    final h = local.hour % 12 == 0 ? 12 : local.hour % 12;
    final m = local.minute.toString().padLeft(2, '0');
    final ampm = local.hour < 12 ? 'AM' : 'PM';
    return '$h:$m $ampm';
  }
}

class _TimelineStep {
  final String label;
  final String subtitle;
  final bool isCompleted;
  final bool isActive;
  final bool isPulsing;

  const _TimelineStep({
    required this.label,
    required this.subtitle,
    required this.isCompleted,
    required this.isActive,
    this.isPulsing = false,
  });
}

class _StepCircle extends StatefulWidget {
  final bool isCompleted;
  final bool isActive;
  final bool isPulsing;

  const _StepCircle({
    required this.isCompleted,
    required this.isActive,
    this.isPulsing = false,
  });

  @override
  State<_StepCircle> createState() => _StepCircleState();
}

class _StepCircleState extends State<_StepCircle>
    with SingleTickerProviderStateMixin {
  late AnimationController _pulseController;
  late Animation<double> _pulseAnim;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    _pulseAnim = Tween<double>(begin: 0.85, end: 1.15).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );
    if (widget.isPulsing) {
      _pulseController.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.isCompleted) {
      return Container(
        width: 24,
        height: 24,
        decoration: BoxDecoration(
          color: AppColors.green,
          shape: BoxShape.circle,
        ),
        child: const Icon(Icons.check_rounded, size: 14, color: Colors.white),
      );
    }

    if (widget.isActive && widget.isPulsing) {
      return ScaleTransition(
        scale: _pulseAnim,
        child: Container(
          width: 24,
          height: 24,
          decoration: BoxDecoration(
            color: context.colors.primary.withOpacity(0.2),
            shape: BoxShape.circle,
            border: Border.all(color: context.colors.primary, width: 2),
          ),
          child: Icon(
            Icons.hourglass_top_rounded,
            size: 12,
            color: context.colors.primary,
          ),
        ),
      );
    }

    if (widget.isActive) {
      return Container(
        width: 24,
        height: 24,
        decoration: BoxDecoration(
          color: context.colors.primary.withOpacity(0.2),
          shape: BoxShape.circle,
          border: Border.all(color: context.colors.primary, width: 2),
        ),
      );
    }

    return Container(
      width: 24,
      height: 24,
      decoration: BoxDecoration(
        color: context.colors.surfaceLight,
        shape: BoxShape.circle,
        border: Border.all(color: context.colors.border, width: 1.5),
      ),
    );
  }
}

class _RiderCard extends StatelessWidget {
  final OrderAssignment assignment;

  const _RiderCard({required this.assignment});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: context.colors.border, width: 0.5),
      ),
      child: Row(
        children: [
          // Avatar
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: context.colors.primary.withOpacity(0.15),
              shape: BoxShape.circle,
            ),
            child:
                assignment.profilePhotoUrl != null
                    ? ClipOval(
                      child: Image.network(
                        assignment.profilePhotoUrl!,
                        fit: BoxFit.cover,
                      ),
                    )
                    : Center(
                      child: Text(
                        assignment.agentName.isNotEmpty
                            ? assignment.agentName[0].toUpperCase()
                            : 'R',
                        style: AppTextStyles.heading3.copyWith(
                          color: context.colors.primary,
                          fontSize: 18,
                        ),
                      ),
                    ),
          ),
          const SizedBox(width: 12),
          // Info
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${assignment.agentName} · ${assignment.role.capitalize()}',
                  style: AppTextStyles.body.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (assignment.vehicleNumber != null)
                  Text(
                    assignment.vehicleNumber!,
                    style: AppTextStyles.bodySmall.copyWith(
                      color: context.colors.textSecondary,
                    ),
                  ),
                if (assignment.rating != null)
                  Row(
                    children: [
                      const Icon(
                        Icons.star_rounded,
                        size: 12,
                        color: AppColors.amber,
                      ),
                      const SizedBox(width: 2),
                      Text(
                        assignment.rating!.toStringAsFixed(1),
                        style: AppTextStyles.caption.copyWith(
                          color: context.colors.textSecondary,
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
          // Call button
          if (assignment.agentPhone != null)
            GestureDetector(
              onTap: () {
                // Launch phone call
              },
              child: Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: AppColors.green.withOpacity(0.15),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: AppColors.green.withOpacity(0.3),
                    width: 1,
                  ),
                ),
                child: const Icon(
                  Icons.phone_rounded,
                  color: AppColors.green,
                  size: 18,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

extension on String {
  String capitalize() =>
      isNotEmpty ? '${this[0].toUpperCase()}${substring(1)}' : this;
}
