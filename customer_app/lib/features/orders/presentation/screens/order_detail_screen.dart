import 'dart:typed_data';
import 'package:pezvo_app/core/services/store_review.dart';

import '../../../../core/widgets/pezvo_extras.dart';
import 'package:flutter/material.dart';
import 'package:pezvo_app/core/widgets/order_qr.dart';
import 'package:printing/printing.dart';
import 'package:pezvo_app/core/widgets/loading_overlay.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:pezvo_app/features/auth/presentation/providers/auth_provider.dart';
import 'package:pezvo_app/features/orders/data/invoice_pdf.dart';
import 'package:pezvo_app/core/constants/app_colors.dart';
import 'package:pezvo_app/core/constants/app_text_styles.dart';
import 'package:pezvo_app/core/providers/app_config_provider.dart';
import 'package:pezvo_app/core/widgets/pezvo_button.dart';
import 'package:pezvo_app/features/orders/data/orders_repository.dart';
import 'package:pezvo_app/features/orders/domain/models/order_detail_model.dart';
import 'package:pezvo_app/features/orders/domain/models/order_item_model.dart';
import 'package:pezvo_app/features/orders/presentation/providers/create_order_provider.dart';
import 'package:pezvo_app/features/orders/presentation/providers/order_provider.dart';
import 'package:pezvo_app/features/orders/presentation/screens/reschedule_pickup_sheet.dart';
import 'package:pezvo_app/features/orders/presentation/screens/change_order_address_sheet.dart';
import 'package:pezvo_app/features/services/data/services_repository.dart';
import 'package:pezvo_app/features/orders/presentation/screens/upi_qr_sheet.dart';
import 'package:pezvo_app/features/orders/presentation/screens/invoice_viewer_screen.dart';
import 'package:pezvo_app/core/theme/app_color_scheme.dart';
import 'package:pezvo_app/core/widgets/gold.dart';
import 'package:pezvo_app/features/orders/presentation/widgets/operational_otp_banner.dart';
import 'package:pezvo_app/features/orders/domain/care_promise.dart';
import 'package:pezvo_app/features/orders/presentation/widgets/order_detail_extras.dart';
import '../../../offers/presentation/widgets/next_order_card.dart';
import '../../../offers/presentation/widgets/offer_ribbon_bar.dart';

class OrderDetailScreen extends ConsumerStatefulWidget {
  final String orderId;

  const OrderDetailScreen({super.key, required this.orderId});

  @override
  ConsumerState<OrderDetailScreen> createState() => _OrderDetailScreenState();
}

class _OrderDetailScreenState extends ConsumerState<OrderDetailScreen> {
  bool _downloadingInvoice = false;

  /// Generate the order's invoice PDF and open the system save/share/print
  /// sheet (the "download" affordance). Honours the admin tax settings.
  Future<void> _downloadInvoice(OrderDetailModel order) async {
    if (_downloadingInvoice) return;
    setState(() => _downloadingInvoice = true);
    try {
      final config = ref.read(appConfigProvider);
      final user = ref.read(authProvider).user;
      final bytes = await buildInvoicePdf(
        order: order,
        config: config,
        customerName: user?.name ?? '',
        customerPhone: user?.phone ?? '',
      );
      await Printing.sharePdf(
        bytes: bytes,
        filename: 'Pezvo-Invoice-${order.orderNumber}.pdf',
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not generate the invoice.')),
        );
      }
    } finally {
      if (mounted) setState(() => _downloadingInvoice = false);
    }
  }

  // Kept from initState: `ref` can't be used once the screen is disposing.
  late final StateController<String?> _activeOrderId;

  @override
  void initState() {
    super.initState();
    _activeOrderId = ref.read(activeOrderIdProvider.notifier);
    // Advertise which order is on screen so the app-wide realtime listener can
    // refresh this detail on payload-less events (reconnect / app foreground).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _activeOrderId.state = widget.orderId;
    });
    // Delivered order on screen: a good moment to ask for a store rating.
    ref.listenManual(orderDetailProvider(widget.orderId), (_, next) {
      final order = next.valueOrNull;
      if (_reviewChecked || order == null) return;
      if (order.effectiveStatus != 'delivered') return;
      _reviewChecked = true;
      Future.delayed(const Duration(seconds: 2), () {
        if (mounted) StoreReview.onDeliveredOrderViewed(order.id);
      });
    }, fireImmediately: true);
  }

  bool _reviewChecked = false;

  @override
  void dispose() {
    // Only clear if we're still the advertised order (a newly-pushed screen
    // may already have claimed it). Deferred: providers can't change while
    // the widget tree is being torn down.
    final controller = _activeOrderId;
    final id = widget.orderId;
    Future.microtask(() {
      try {
        if (controller.state == id) controller.state = null;
      } catch (_) {
        // The app is shutting down and the provider is already gone.
      }
    });
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final orderId = widget.orderId;
    final orderAsync = ref.watch(orderDetailProvider(orderId));

    return Scaffold(
      backgroundColor: context.colors.background,
      appBar: orderAsync.when(
        loading: () => _buildAppBar(context, null),
        error: (_, __) => _buildAppBar(context, null),
        data: (order) => _buildAppBar(context, order),
      ),
      body: orderAsync.when(
        loading:
            () => const Center(
              child: AppLoader(message: 'Loading order details…'),
            ),
        error:
            (e, _) => Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.error_outline_rounded,
                    color: context.colors.textSecondary,
                    size: 48,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Failed to load order details',
                    style: AppTextStyles.body.copyWith(
                      color: context.colors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: () => ref.refresh(orderDetailProvider(orderId)),
                    child: Text(
                      'Retry',
                      style: TextStyle(color: context.colors.primary),
                    ),
                  ),
                ],
              ),
            ),
        data: (order) => _OrderDetailContent(order: order),
      ),
    );
  }

  AppBar _buildAppBar(BuildContext context, OrderDetailModel? order) {
    Color statusColor = context.colors.primary;
    String statusLabel = 'Loading…';

    if (order != null) {
      statusLabel = order.statusLabel;
      switch (order.effectiveStatus) {
        case 'delivered':
          statusColor = AppColors.green;
          break;
        case 'cancelled':
          statusColor = AppColors.red;
          break;
        case 'picked_up':
        case 'pickedup':
        case 'at_facility':
        case 'atfacility':
        case 'washing':
        case 'ironing':
        case 'processing':
        case 'inprocess':
        case 'in_process':
        case 'ready':
        case 'readyfordelivery':
        case 'ready_for_delivery':
        case 'out_for_delivery':
        case 'outfordelivery':
          statusColor = context.colors.primary;
          break;
        default:
          statusColor = AppColors.amber;
      }
    }

    return AppBar(
      backgroundColor: context.colors.surface,
      elevation: 0,
      leading: IconButton(
        icon: Icon(
          Icons.arrow_back_ios_new_rounded,
          color: context.colors.textPrimary,
          size: 20,
        ),
        // Opened from a notification there may be nothing to go back to.
        onPressed: () => context.canPop() ? context.pop() : context.go('/home'),
      ),
      title: const Text('Order Detail', style: AppTextStyles.heading3),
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
        if (order != null && order.hasBill)
          IconButton(
            tooltip: 'Download invoice',
            icon:
                _downloadingInvoice
                    ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                    : Icon(
                      Icons.receipt_long_rounded,
                      color: context.colors.textPrimary,
                      size: 22,
                    ),
            onPressed:
                _downloadingInvoice ? null : () => _downloadInvoice(order),
          ),
        if (order != null)
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: statusColor.withOpacity(0.12),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                statusLabel,
                style: AppTextStyles.caption.copyWith(
                  color: statusColor,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _OrderDetailContent extends ConsumerWidget {
  final OrderDetailModel order;

  const _OrderDetailContent({required this.order});

  // Whether the pre-pickup action row (Add items / Reschedule) is shown at all.
  bool get _isPrePickup {
    const s = [
      'pending',
      'confirmed',
      'riderassigned',
      'rider_assigned',
      'pickupinprogress',
    ];
    return s.contains(order.status.toLowerCase());
  }

  // Reschedule is refused by the backend once the rider has arrived
  // (PickupInProgress) — OrderService.RescheduleOrderAsync only allows
  // Pending/Confirmed/RiderAssigned. Gate the button on the same set so we
  // never offer a doomed reschedule.
  bool get _canReschedule {
    const s = ['pending', 'confirmed', 'riderassigned', 'rider_assigned'];
    return s.contains(order.status.toLowerCase());
  }

  bool get _isCancellable {
    const s = ['pending', 'confirmed'];
    return s.contains(order.status.toLowerCase());
  }

  /// Payment is collected by the rider/operator at the door (they show a UPI
  /// QR for the customer to scan, or take cash) — so the customer app does NOT
  /// show its own "Pay via UPI" button. Kept as a single switch in case online
  /// prepay is reintroduced later.
  bool _canPayUpi(String vpa) => false;

  /// "Reorder" / book-my-usual: pre-fills the create-order flow with this
  /// order's items (matched by name against the live catalog) and drops the
  /// customer into the booking flow to pick a fresh slot + address. Falls back
  /// to a blank flow if nothing matches (rider tags items at pickup).
  Future<void> _reorder(
    BuildContext context,
    WidgetRef ref,
    OrderDetailModel order,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    var matched = 0;
    try {
      final catalog =
          (await ref.read(servicesRepositoryProvider).getServices()).data ?? [];
      matched = ref
          .read(createOrderFlowProvider.notifier)
          .prefillFromOrder(order.items, catalog);
    } catch (_) {
      // Ignore — proceed with whatever prefilled (or a blank flow).
    }
    if (!context.mounted) return;
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          matched > 0
              ? 'Your usual is ready — just pick a pickup slot.'
              : 'Start your order — the rider will count items at pickup.',
        ),
      ),
    );
    context.push('/order/services');
  }

  /// Everything a customer can change before pickup, in one place.
  void _showEditSheet(BuildContext context, WidgetRef ref) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: context.colors.surface,
      builder: (sheet) {
        Widget option(
          IconData icon,
          String title,
          String subtitle,
          VoidCallback onTap, {
          Color? color,
        }) => ListTile(
          leading: Icon(icon, color: color ?? sheet.colors.primary),
          title: Text(
            title,
            style: TextStyle(
              fontWeight: FontWeight.w600,
              color: color ?? sheet.colors.textPrimary,
            ),
          ),
          subtitle: Text(subtitle),
          minVerticalPadding: 12,
          onTap: () {
            Navigator.pop(sheet);
            onTap();
          },
        );
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text('Edit order', style: AppTextStyles.heading3),
              ),
              if (_canReschedule)
                option(
                  Icons.schedule_rounded,
                  'Change pickup time',
                  order.pickupSlot?.displayFull ?? 'Pick a new time',
                  () => showReschedulePickupSheet(context, orderId: order.id),
                ),
              if (_canReschedule && order.address != null)
                option(
                  Icons.location_on_outlined,
                  'Change address',
                  order.address!.addressLine1,
                  () => showChangeOrderAddressSheet(
                    context,
                    orderId: order.id,
                    currentAddressId: order.address!.id,
                  ),
                ),
              if (order.address != null)
                option(
                  Icons.add_rounded,
                  'Add items',
                  'See the exact price before pickup',
                  () => context.push('/order/${order.id}/add-items'),
                ),
              if (_isCancellable)
                option(
                  Icons.close_rounded,
                  'Cancel order',
                  'Possible until a rider is assigned',
                  () => _cancelOrder(context, ref),
                  color: sheet.colors.red,
                ),
              if (!_canReschedule)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                  child: Text(
                    'Your rider is on the way, so the time and address can’t '
                    'be changed now. Call the rider if something’s wrong.',
                    style: AppTextStyles.caption.copyWith(
                      color: sheet.colors.textSecondary,
                    ),
                  ),
                ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
  }

  Future<void> _cancelOrder(BuildContext context, WidgetRef ref) async {
    final ok = await showDialog<bool>(
      context: context,
      builder:
          (d) => AlertDialog(
            title: const Text('Cancel this order?'),
            content: const Text(
              'This will cancel your pickup. Any Pezvo Cash used is refunded.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(d, false),
                child: const Text('Keep order'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(d, true),
                child: const Text(
                  'Cancel order',
                  style: TextStyle(color: AppColors.red),
                ),
              ),
            ],
          ),
    );
    if (ok != true) return;
    try {
      await ref.read(ordersRepositoryProvider).cancelOrder(orderId: order.id);
      ref.invalidate(orderDetailProvider(order.id));
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Order cancelled.')));
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Could not cancel: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final upiVpa = ref.watch(appConfigProvider).upiVpa;
    final upiPayeeName = ref.watch(appConfigProvider).upiPayeeName;
    return Column(
      children: [
        Expanded(
          child: RefreshIndicator(
            onRefresh: () => ref.refresh(orderDetailProvider(order.id).future),
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Pickup / delivery OTP — the customer reads this to the rider
                  // at the door. Shown here as well as on the tracker so it's
                  // visible no matter where the order was opened from.
                  if (order.pickupOtp != null && order.pickupOtp!.isNotEmpty)
                    OperationalOtpBanner(
                      otp: order.pickupOtp!,
                      title: 'SHOW THIS PICKUP CODE TO THE RIDER',
                      help:
                          'Your rider enters this code after you approve the final item count.',
                    ),
                  if (order.deliveryOtp != null &&
                      order.deliveryOtp!.isNotEmpty)
                    OperationalOtpBanner(
                      otp: order.deliveryOtp!,
                      title: 'SHOW THIS DELIVERY CODE TO THE RIDER',
                      help:
                          'Your rider enters this code after handing the order back to you.',
                    ),
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Offer ribbon only for `orders` ribbons (next booking).
                        const OfferRibbonBar(
                          screen: 'orders',
                          forceStyle: 'teal',
                          navigateOnApply: false,
                          margin: EdgeInsets.only(bottom: 12),
                        ),
                        _OrderStatusHero(order: order),
                        if (order.needsDeliveryChoice) ...[
                          const SizedBox(height: 12),
                          ChooseDeliveryCard(orderId: order.id),
                        ],
                        if (DeliveryTimeCard.showsFor(order) &&
                            order.effectiveStatus != 'delivered' &&
                            order.effectiveStatus != 'cancelled') ...[
                          const SizedBox(height: 12),
                          DeliveryTimeCard(order: order),
                        ],
                        const CarePromiseSeal(margin: EdgeInsets.only(top: 12)),
                        const NextOrderCard(margin: EdgeInsets.only(top: 12)),
                        const SizedBox(height: 18),
                        // ITEMS section — grouped by service
                        _SectionHeader(title: 'ITEMS'),
                        const SizedBox(height: 8),
                        if (order.isAwaitingCount && order.items.isEmpty)
                          Container(
                            margin: const EdgeInsets.only(bottom: 16),
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: context.colors.primary.withOpacity(0.05),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: context.colors.primary.withOpacity(0.25),
                                width: 0.8,
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.local_shipping_outlined,
                                  size: 18,
                                  color: context.colors.primary,
                                ),
                                SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    ((order.careLevelName ?? '').isNotEmpty
                                            ? 'Ironing · ${order.careLevelName}. '
                                            : '') +
                                        (order.walletRequested
                                            ? 'Rider will count your items at pickup. The final bill will appear here once they\u{2019}re done. Your Pezvo Cash will be used on that bill, from the balance left then.'
                                            : 'Rider will count your items at pickup. The final bill will appear here once they\u{2019}re done.'),
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: context.colors.textPrimary,
                                      height: 1.4,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          )
                        else
                          ..._buildGroupedItems(order),
                        const SizedBox(height: 16),

                        // Garments tagged at intake, with photos and notes.
                        if (order.garments.isNotEmpty) ...[
                          _SectionHeader(
                            title: 'YOUR GARMENTS (${order.garments.length})',
                          ),
                          const SizedBox(height: 8),
                          GarmentsSection(garments: order.garments),
                          const SizedBox(height: 16),
                        ],

                        // Price breakdown — hidden until items exist
                        if (!order.isAwaitingCount ||
                            order.items.isNotEmpty) ...[
                          _SectionHeader(title: 'PRICE BREAKDOWN'),
                          const SizedBox(height: 8),
                          Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: context.colors.surface,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: context.colors.border,
                                width: 0.5,
                              ),
                            ),
                            child: Column(
                              children: [
                                _PriceRow(
                                  label: 'Subtotal',
                                  amount: order.subTotal,
                                ),
                                if (order.studentDiscount > 0) ...[
                                  const SizedBox(height: 8),
                                  _PriceRow(
                                    label: 'Student discount',
                                    amount: -order.studentDiscount,
                                    valueColor: AppColors.green,
                                  ),
                                ],
                                if (order.coinDiscount > 0) ...[
                                  const SizedBox(height: 8),
                                  _PriceRow(
                                    label: 'Coins used',
                                    amount: -order.coinDiscount,
                                    valueColor: AppColors.green,
                                  ),
                                ],
                                if (order.expressCharge > 0) ...[
                                  const SizedBox(height: 8),
                                  _PriceRow(
                                    label: 'Express delivery',
                                    amount: order.expressCharge,
                                  ),
                                ],
                                if (order.adminDiscount > 0) ...[
                                  const SizedBox(height: 8),
                                  _PriceRow(
                                    label: 'Admin discount',
                                    amount: -order.adminDiscount,
                                    valueColor: AppColors.green,
                                  ),
                                ],
                                if (order.couponDiscount > 0) ...[
                                  const SizedBox(height: 8),
                                  _PriceRow(
                                    label:
                                        (order.appliedCouponCode != null &&
                                                order
                                                    .appliedCouponCode!
                                                    .isNotEmpty)
                                            ? 'Coupon (${order.appliedCouponCode})'
                                            : 'Coupon',
                                    amount: -order.couponDiscount,
                                    valueColor: AppColors.green,
                                  ),
                                ],
                                if (order.walletDiscount > 0) ...[
                                  const SizedBox(height: 8),
                                  _PriceRow(
                                    label: 'Pezvo Cash used',
                                    amount: -order.walletDiscount,
                                    valueColor: AppColors.green,
                                  ),
                                ],
                                const SizedBox(height: 10),
                                Divider(
                                  color: context.colors.divider,
                                  height: 1,
                                ),
                                const SizedBox(height: 10),
                                _PriceRow(
                                  label: 'Total paid',
                                  amount: order.totalAmount,
                                  isBold: true,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),
                        ],

                        // ── Invoice (view / download / share) ──
                        // Only once items are counted: before that there's no
                        // bill to invoice.
                        if (order.hasBill) ...[
                          _SectionHeader(title: 'INVOICE'),
                          const SizedBox(height: 8),
                          _InvoiceCard(order: order),
                          const SizedBox(height: 16),
                        ],

                        // Pickup photos
                        if (order.pickupPhotoUrls.isNotEmpty) ...[
                          _SectionHeader(
                            title:
                                'PICKUP PHOTOS (${order.totalItemCount} ITEMS)',
                          ),
                          const SizedBox(height: 8),
                          Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: context.colors.surface,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: context.colors.border,
                                width: 0.5,
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    ...order.pickupPhotoUrls
                                        .take(4)
                                        .map(
                                          (url) => Container(
                                            margin: const EdgeInsets.only(
                                              right: 8,
                                            ),
                                            width: 56,
                                            height: 56,
                                            decoration: BoxDecoration(
                                              color:
                                                  context.colors.surfaceLight,
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                              image: DecorationImage(
                                                image: NetworkImage(url),
                                                fit: BoxFit.cover,
                                              ),
                                            ),
                                          ),
                                        ),
                                    if (order.pickupPhotoUrls.length > 4)
                                      Container(
                                        width: 56,
                                        height: 56,
                                        decoration: BoxDecoration(
                                          color: context.colors.surfaceLight,
                                          borderRadius: BorderRadius.circular(
                                            8,
                                          ),
                                        ),
                                        child: Center(
                                          child: Text(
                                            '+${order.pickupPhotoUrls.length - 4}',
                                            style: AppTextStyles.body.copyWith(
                                              color:
                                                  context.colors.textSecondary,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                GestureDetector(
                                  onTap:
                                      () => context.push(
                                        '/order/${order.id}/photos',
                                        extra: order.pickupPhotoUrls,
                                      ),
                                  child: Text(
                                    'View all →',
                                    style: AppTextStyles.body.copyWith(
                                      color: context.colors.brandBlue,
                                      fontWeight: FontWeight.w600,
                                      fontSize: 13,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),
                        ],

                        // Pickup slot + selected address
                        if (order.pickupSlot != null ||
                            order.address != null) ...[
                          _SectionHeader(title: 'PICKUP'),
                          const SizedBox(height: 8),
                          Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: context.colors.surface,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: context.colors.border,
                                width: 0.5,
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (order.pickupSlot != null)
                                  _PickupRow(
                                    icon: Icons.schedule_rounded,
                                    label: 'Time slot',
                                    value: order.pickupSlot!.displayFull,
                                    onChange:
                                        _canReschedule
                                            ? () => showReschedulePickupSheet(
                                              context,
                                              orderId: order.id,
                                            )
                                            : null,
                                  ),
                                if (order.pickupSlot != null &&
                                    order.address != null)
                                  const SizedBox(height: 12),
                                if (order.address != null)
                                  _PickupRow(
                                    icon: Icons.location_on_outlined,
                                    label: order.address!.label,
                                    value: [
                                          order.address!.addressLine1,
                                          order.address!.addressLine2,
                                          order.address!.city,
                                          order.address!.pincode,
                                        ]
                                        .where(
                                          (e) =>
                                              e != null && e.trim().isNotEmpty,
                                        )
                                        .join(', '),
                                    onChange:
                                        _canReschedule
                                            ? () => showChangeOrderAddressSheet(
                                              context,
                                              orderId: order.id,
                                              currentAddressId:
                                                  order.address!.id,
                                            )
                                            : null,
                                  ),
                                if (order.isGoldenHour &&
                                    order.goldenHourRupees > 0) ...[
                                  const SizedBox(height: 10),
                                  Row(
                                    children: [
                                      Icon(
                                        Icons.wb_sunny_outlined,
                                        size: 16,
                                        color: GoldTones.text(context),
                                      ),
                                      const SizedBox(width: 6),
                                      Expanded(
                                        child: Text(
                                          'Golden hour pickup · +₹${order.goldenHourRupees} bonus on delivery',
                                          style: TextStyle(
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w600,
                                            color: GoldTones.text(context),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                                if (_canReschedule) ...[
                                  const SizedBox(height: 10),
                                  Text(
                                    'You can change the time or address until '
                                    'the rider is on the way.',
                                    style: AppTextStyles.caption.copyWith(
                                      color: context.colors.textHint,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),
                        ],

                        // Timeline
                        _SectionHeader(title: 'TIMELINE'),
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: context.colors.surface,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: context.colors.border,
                              width: 0.5,
                            ),
                          ),
                          child: _OrderTimeline(order: order),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),

        // Bottom buttons
        Container(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          decoration: BoxDecoration(
            color: context.colors.surface,
            border: Border(
              top: BorderSide(color: context.colors.border, width: 0.5),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Pay via UPI — available whenever the bill is unpaid and the
              // order isn't finished/cancelled, so the customer can pay at
              // pickup or delivery from any UPI app.
              if (_canPayUpi(upiVpa)) ...[
                SizedBox(
                  width: double.infinity,
                  child: PezvoButton(
                    label:
                        'Pay ₹${order.totalAmount.toStringAsFixed(0)} via UPI',
                    icon: Icons.qr_code_2_rounded,
                    onPressed:
                        () => showUpiQrSheet(
                          context,
                          vpa: upiVpa,
                          payeeName: upiPayeeName,
                          amount: order.totalAmount,
                          orderNumber: order.orderNumber,
                        ),
                  ),
                ),
                const SizedBox(height: 10),
              ],
              if (_isPrePickup) ...[
                SizedBox(
                  width: double.infinity,
                  child: PezvoButton(
                    label: 'Edit order',
                    type: PezvoButtonType.outline,
                    icon: Icons.edit_outlined,
                    onPressed: () => _showEditSheet(context, ref),
                  ),
                ),
              ] else
                Row(
                  children: [
                    Expanded(
                      child: PezvoButton(
                        label: 'Reorder',
                        type: PezvoButtonType.outline,
                        icon: Icons.replay_rounded,
                        onPressed: () => _reorder(context, ref, order),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: PezvoButton(
                        label: 'Rate Order',
                        icon: Icons.star_rounded,
                        onPressed: () {
                          _showRatingDialog(context, order.id);
                        },
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ],
    );
  }

  List<Widget> _buildGroupedItems(OrderDetailModel order) {
    // Group items by serviceName
    final Map<String, List<OrderItemModel>> grouped = {};
    for (final item in order.items) {
      final key = item.serviceName.isNotEmpty ? item.serviceName : 'Items';
      grouped.putIfAbsent(key, () => []).add(item);
    }

    return grouped.entries.map((entry) {
      final serviceName = entry.key;
      final items = entry.value;
      final serviceTotal = items.fold<double>(0, (sum, i) => sum + i.subtotal);

      return Container(
        margin: const EdgeInsets.only(bottom: 10),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.border, width: 0.5),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Service header
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: 0.06),
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(12),
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      serviceName,
                      style: AppTextStyles.body.copyWith(
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                        color: AppColors.primary,
                      ),
                    ),
                  ),
                  Text(
                    '₹${serviceTotal.toStringAsFixed(0)}',
                    style: AppTextStyles.body.copyWith(
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                      color: AppColors.primary,
                    ),
                  ),
                ],
              ),
            ),
            // Item rows
            ...items.map((item) {
              // Care level lines show the level badge and what it promises.
              final hasLevel = item.careLevelCode != null;
              final promise =
                  hasLevel
                      ? carePromiseFor(
                        promise: item.carePromise,
                        code: item.careLevelCode,
                        promisedBy: order.promisedBy,
                        turnaroundHours: order.careTurnaroundHours,
                      )
                      : null;
              return Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 8,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 6,
                            runSpacing: 2,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                item.garmentTypeName,
                                style: AppTextStyles.body.copyWith(
                                  fontSize: 13,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                              if (hasLevel)
                                CareLevelBadge(
                                  code: item.careLevelCode,
                                  name:
                                      item.careLevelName ?? item.treatmentName,
                                ),
                            ],
                          ),
                          CarePromiseText(promise: promise),
                        ],
                      ),
                    ),
                    Text(
                      '× ${item.quantity}',
                      style: AppTextStyles.bodySmall.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(width: 12),
                    SizedBox(
                      width: 50,
                      child: Text(
                        '₹${item.subtotal.toStringAsFixed(0)}',
                        textAlign: TextAlign.right,
                        style: AppTextStyles.body.copyWith(
                          fontWeight: FontWeight.w600,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }),
            const SizedBox(height: 4),
          ],
        ),
      );
    }).toList();
  }

  void _showRatingDialog(BuildContext context, String orderId) {
    showModalBottomSheet(
      context: context,
      backgroundColor: context.colors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => _RatingSheet(orderId: orderId),
    );
  }
}

class _OrderTimeline extends StatelessWidget {
  final OrderDetailModel order;

  const _OrderTimeline({required this.order});

  // Returns the visible events in reverse-chronological order (latest first).
  // We surface every stage the backend has a timestamp for so the customer
  // sees the exact same story the facility and rider apps show — processing
  // label reflects the actual facility sub-stage in flight (washing / ironing
  // / ready) when available.
  List<_TimelineEvent> get _events {
    final events = <_TimelineEvent>[];
    final received = order.garmentsReceivedAt;

    if (order.deliveredAt != null) {
      events.add(
        _TimelineEvent(
          label: 'Delivered',
          date: order.deliveredAt!,
          color: AppColors.green,
        ),
      );
    }

    if (order.outForDeliveryAt != null) {
      events.add(
        _TimelineEvent(
          label: 'Out for delivery',
          date: order.outForDeliveryAt!,
          color: AppColors.primary,
        ),
      );
    }

    if (order.readyAt != null) {
      events.add(
        _TimelineEvent(
          label: 'Ready for delivery',
          date: order.readyAt!,
          color: AppColors.primary,
        ),
      );
    }

    if (order.processingStartedAt != null) {
      final stage = order.facilityStage?.toLowerCase();
      final label =
          (stage == 'ironing')
              ? 'Ironing started'
              : (stage == 'washing')
              ? 'Washing started'
              : 'Processing started';
      events.add(
        _TimelineEvent(
          label: label,
          date: order.processingStartedAt!,
          color: AppColors.primary,
        ),
      );
    }

    if (received != null) {
      final n = order.garmentsReceivedCount;
      events.add(
        _TimelineEvent(
          label:
              n != null && n > 0
                  ? 'We received your $n garment${n == 1 ? '' : 's'}'
                  : 'We received your garments',
          date: received,
          color: AppColors.green,
        ),
      );
    }

    if (order.facilityReceivedAt != null) {
      events.add(
        _TimelineEvent(
          label: 'Received at facility',
          date: order.facilityReceivedAt!,
          color: AppColors.primary,
        ),
      );
    }

    if (order.pickedUpAt != null) {
      events.add(
        _TimelineEvent(
          label: 'Picked up',
          date: order.pickedUpAt!,
          color: AppColors.green,
        ),
      );
    }

    events.add(
      _TimelineEvent(
        label: 'Order placed',
        date: order.createdAt,
        color: AppColors.primary,
      ),
    );

    return events;
  }

  @override
  Widget build(BuildContext context) {
    final events = _events;
    return Column(
      children: List.generate(events.length, (i) {
        final event = events[i];
        final isLast = i == events.length - 1;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Column(
              children: [
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: event.color,
                    shape: BoxShape.circle,
                  ),
                ),
                if (!isLast)
                  Container(
                    width: 1.5,
                    height: 36,
                    color: context.colors.border,
                  ),
              ],
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      event.label,
                      style: AppTextStyles.body.copyWith(
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                      ),
                    ),
                    Text(
                      DateFormat('d MMM, h:mm a').format(event.date.toLocal()),
                      style: AppTextStyles.bodySmall.copyWith(
                        color: context.colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      }),
    );
  }
}

class _TimelineEvent {
  final String label;
  final DateTime date;
  final Color color;

  const _TimelineEvent({
    required this.label,
    required this.date,
    required this.color,
  });
}

class _PickupRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final VoidCallback? onChange;
  const _PickupRow({
    required this.icon,
    required this.label,
    required this.value,
    this.onChange,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: context.colors.primary),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: AppTextStyles.caption.copyWith(
                  color: context.colors.textSecondary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                value,
                style: AppTextStyles.body.copyWith(
                  color: context.colors.textPrimary,
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                ),
              ),
            ],
          ),
        ),
        if (onChange != null)
          TextButton(
            onPressed: onChange,
            style: TextButton.styleFrom(
              minimumSize: const Size(64, 40),
              foregroundColor: context.colors.primary,
            ),
            child: Text(
              'Change',
              semanticsLabel: 'Change $label',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
      ],
    );
  }
}

// ─── Invoice card: view / download / share the order's invoice PDF ───────────

class _InvoiceCard extends ConsumerStatefulWidget {
  final OrderDetailModel order;
  const _InvoiceCard({required this.order});

  @override
  ConsumerState<_InvoiceCard> createState() => _InvoiceCardState();
}

class _InvoiceCardState extends ConsumerState<_InvoiceCard> {
  bool _busy = false;

  Future<Uint8List> _generate() async {
    final config = ref.read(appConfigProvider);
    final user = ref.read(authProvider).user;
    return buildInvoicePdf(
      order: widget.order,
      config: config,
      customerName: user?.name ?? '',
      customerPhone: user?.phone ?? '',
    );
  }

  Future<void> _run(Future<void> Function(Uint8List) action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action(await _generate());
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not generate the invoice.')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // Opens the invoice in an in-app viewer (not the system print sheet).
  void _view() => _run(
    (b) => InvoiceViewerScreen.open(
      context,
      bytes: b,
      filename: 'Pezvo-Invoice-${widget.order.orderNumber}.pdf',
      orderNumber: widget.order.orderNumber,
    ),
  );
  void _share() => _run(
    (b) => Printing.sharePdf(
      bytes: b,
      filename: 'Pezvo-Invoice-${widget.order.orderNumber}.pdf',
    ),
  );

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final taxOn = ref.watch(appConfigProvider).taxEnabled;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: c.border, width: 0.5),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: AppColors.green.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: const Icon(
                  Icons.receipt_long_rounded,
                  color: AppColors.green,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      taxOn ? 'Tax Invoice' : 'Invoice',
                      style: AppTextStyles.body.copyWith(
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                        color: c.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      'Pezvo-Invoice-${widget.order.orderNumber}.pdf',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.caption.copyWith(
                        color: c.textSecondary,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.green.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  'READY',
                  style: AppTextStyles.caption.copyWith(
                    color: AppColors.green,
                    fontWeight: FontWeight.w800,
                    fontSize: 9,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_busy)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 6),
              child: SizedBox(
                height: 20,
                width: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          else
            Row(
              children: [
                Expanded(
                  child: _InvoiceBtn(
                    icon: Icons.visibility_outlined,
                    label: 'View',
                    filled: false,
                    onTap: _view,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _InvoiceBtn(
                    icon: Icons.download_rounded,
                    label: 'Download',
                    filled: true,
                    onTap: _share,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _InvoiceBtn(
                    icon: Icons.ios_share_rounded,
                    label: 'Share',
                    filled: false,
                    onTap: _share,
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _InvoiceBtn extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool filled;
  final VoidCallback onTap;

  const _InvoiceBtn({
    required this.icon,
    required this.label,
    required this.filled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          gradient:
              filled
                  ? const LinearGradient(
                    colors: [AppColors.brandBlue, AppColors.brandBlueDark],
                  )
                  : null,
          color: filled ? null : c.surface,
          borderRadius: BorderRadius.circular(10),
          border: filled ? null : Border.all(color: c.border, width: 1.2),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 15, color: filled ? Colors.white : c.textPrimary),
            const SizedBox(width: 5),
            Text(
              label,
              style: AppTextStyles.caption.copyWith(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: filled ? Colors.white : c.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String title;
  const _SectionHeader({required this.title});

  @override
  Widget build(BuildContext context) {
    return Text(
      title,
      style: AppTextStyles.caption.copyWith(
        color: context.colors.textSecondary,
        letterSpacing: 1.2,
        fontWeight: FontWeight.w600,
      ),
    );
  }
}

class _PriceRow extends StatelessWidget {
  final String label;
  final double amount;
  final Color? valueColor;
  final bool isBold;

  const _PriceRow({
    required this.label,
    required this.amount,
    this.valueColor,
    this.isBold = false,
  });

  @override
  Widget build(BuildContext context) {
    final style =
        isBold
            ? AppTextStyles.body.copyWith(fontWeight: FontWeight.w700)
            : AppTextStyles.body.copyWith(color: context.colors.textSecondary);

    final isNeg = amount < 0;
    final display = '${isNeg ? '-₹' : '₹'}${amount.abs().toStringAsFixed(0)}';

    return Row(
      children: [
        Expanded(child: Text(label, style: style)),
        Text(
          display,
          style: style.copyWith(
            color:
                valueColor ??
                (isBold
                    ? context.colors.textPrimary
                    : context.colors.textSecondary),
          ),
        ),
      ],
    );
  }
}

class _RatingSheet extends ConsumerStatefulWidget {
  final String orderId;
  const _RatingSheet({required this.orderId});

  @override
  ConsumerState<_RatingSheet> createState() => _RatingSheetState();
}

class _RatingSheetState extends ConsumerState<_RatingSheet> {
  int _rating = 0;
  final TextEditingController _commentController = TextEditingController();
  bool _submitting = false;

  @override
  void dispose() {
    _commentController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() => _submitting = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref
          .read(ordersRepositoryProvider)
          .submitRating(
            orderId: widget.orderId,
            rating: _rating,
            comment: _commentController.text.trim(),
          );
    } catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      messenger.showSnackBar(
        SnackBar(
          content: Text('Could not submit rating: $e'),
          backgroundColor: AppColors.red,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    if (!mounted) return;
    Navigator.pop(context);
    messenger.showSnackBar(
      const SnackBar(
        content: Text('Thank you for your feedback!'),
        backgroundColor: AppColors.green,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        left: 24,
        right: 24,
        top: 24,
        bottom: MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Rate your order', style: AppTextStyles.heading3),
          const SizedBox(height: 20),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(5, (i) {
              return GestureDetector(
                onTap:
                    _submitting ? null : () => setState(() => _rating = i + 1),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Icon(
                    i < _rating
                        ? Icons.star_rounded
                        : Icons.star_border_rounded,
                    size: 36,
                    color: AppColors.amber,
                  ),
                ),
              );
            }),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _commentController,
            enabled: !_submitting,
            maxLines: 3,
            maxLength: 500,
            decoration: InputDecoration(
              hintText: 'Anything to add? (optional)',
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
          const SizedBox(height: 12),
          PezvoButton(
            label: _submitting ? 'Submitting…' : 'Submit Rating',
            onPressed: (_rating > 0 && !_submitting) ? _submit : null,
          ),
        ],
      ),
    );
  }
}

/// Premium status card at the top of order detail: where the order is,
/// progress, and anything earned (golden hour bonus, cashback, Pezvo Cash used).
class _OrderStatusHero extends StatelessWidget {
  const _OrderStatusHero({required this.order});
  final OrderDetailModel order;

  int get _step => switch (order.effectiveStatus) {
    'picked_up' || 'pickedup' => 0,
    'at_facility' || 'atfacility' => 1,
    'washing' ||
    'ironing' ||
    'processing' ||
    'inprocess' ||
    'in_process' ||
    'ready' ||
    'readyfordelivery' ||
    'ready_for_delivery' => 2,
    'out_for_delivery' || 'outfordelivery' => 3,
    'delivered' => 4,
    _ => -1,
  };

  @override
  Widget build(BuildContext context) {
    final status = order.effectiveStatus;
    final delivered = status == 'delivered';
    final cancelled = status == 'cancelled';
    final title =
        delivered
            ? 'Your clothes are back'
            : cancelled
            ? 'Order cancelled'
            : order.statusLabel;
    final local = (delivered ? order.deliveredAt : order.createdAt)?.toLocal();
    final when = local == null ? '' : DateFormat('d MMM, h:mm a').format(local);
    final extras = [
      if (delivered && order.isGoldenHour && order.goldenHourRupees > 0)
        '+₹${order.goldenHourRupees} golden hour bonus',
      if (delivered && order.cashbackAmount >= 1)
        '+₹${order.cashbackAmount.toStringAsFixed(0)} cashback',
      if (order.walletDiscount > 0)
        '₹${order.walletDiscount.toStringAsFixed(0)} Pezvo Cash used',
      if (!delivered && !cancelled && order.pickupSlot != null)
        'Pickup ${order.pickupSlot!.displayFull}',
    ];
    final step = _step;
    return PremiumCard(
      dimmed: cancelled,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  delivered
                      ? 'Delivered · $when'
                      : '${order.orderNumber}${when.isEmpty ? '' : ' · $when'}',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: GoldTones.light,
                  ),
                ),
              ),
              // Order QR: rider / shop scan it instead of typing the number.
              OrderQrButton(
                orderId: order.id,
                orderNumber: order.orderNumber,
                onDark: true,
              ),
            ],
          ),
          const SizedBox(height: 3),
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (order.hasPremiumCare && !cancelled) const PremiumCareChip(),
            ],
          ),
          if (!cancelled) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                for (var i = 0; i < 5; i++) ...[
                  if (i > 0) const SizedBox(width: 4),
                  Expanded(
                    child: Container(
                      height: 5,
                      decoration: BoxDecoration(
                        color:
                            i <= step
                                ? (delivered
                                    ? AppColors.gold
                                    : const Color(0xFF5FC9D6))
                                : Colors.white.withValues(alpha: .2),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ],
          if (extras.isNotEmpty) ...[
            const SizedBox(height: 9),
            Text(
              extras.join(' · '),
              style: TextStyle(
                fontSize: 12.5,
                color: delivered ? GoldTones.light : premiumSoft,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
