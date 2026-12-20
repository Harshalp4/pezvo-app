import 'package:pezvo_app/core/utils/slot_format.dart';
import 'package:pezvo_app/core/widgets/gold.dart';
import 'package:pezvo_app/features/home/presentation/widgets/home_quick_book.dart'
    show bookAgainFromOrder;
import 'package:flutter/material.dart';
import 'package:printing/printing.dart';
import 'package:pezvo_app/core/widgets/loading_overlay.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:pezvo_app/core/constants/app_colors.dart';
import 'package:pezvo_app/core/constants/app_text_styles.dart';
import 'package:pezvo_app/core/providers/app_config_provider.dart';
import 'package:pezvo_app/core/widgets/shimmer_loader.dart';
import 'package:pezvo_app/features/auth/presentation/providers/auth_provider.dart';
import 'package:pezvo_app/features/orders/data/invoice_pdf.dart';
import 'package:pezvo_app/features/orders/domain/models/order_model.dart';
import 'package:pezvo_app/features/orders/presentation/providers/order_provider.dart';
import 'package:pezvo_app/core/theme/app_color_scheme.dart';

const _filterTabs = ['All', 'Active', 'Completed', 'Cancelled'];

class OrderHistoryScreen extends ConsumerStatefulWidget {
  const OrderHistoryScreen({super.key});

  @override
  ConsumerState<OrderHistoryScreen> createState() => _OrderHistoryScreenState();
}

class _OrderHistoryScreenState extends ConsumerState<OrderHistoryScreen> {
  String _selectedFilter = 'All';
  final ScrollController _scrollController = ScrollController();
  // The order whose invoice is being prepared (shows a spinner on that row).
  String? _invoicingId;

  /// Fetch the full order (list rows lack line items), build the invoice PDF,
  /// and open the save/share sheet — without opening the order first.
  Future<void> _downloadInvoice(String orderId) async {
    if (_invoicingId != null) return;
    setState(() => _invoicingId = orderId);
    try {
      final order = await ref.read(orderDetailProvider(orderId).future);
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
      if (mounted) setState(() => _invoicingId = null);
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(ordersListProvider.notifier).loadOrders();
    });
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!mounted) return;
    if (_scrollController.position.pixels >=
        _scrollController.position.maxScrollExtent - 200) {
      ref.read(ordersListProvider.notifier).loadMore();
    }
  }

  void _applyFilter(String filter) {
    setState(() => _selectedFilter = filter);
    ref.read(ordersListProvider.notifier).loadOrders(statusFilter: filter);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(ordersListProvider);

    return Scaffold(
      backgroundColor: context.colors.background,
      appBar: AppBar(
        // Match the page background so the top flows into the body — no white patch.
        backgroundColor: context.colors.background,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        automaticallyImplyLeading: false,
        leading:
            context.canPop()
                ? IconButton(
                  tooltip: 'Back',
                  icon: Icon(
                    Icons.arrow_back_rounded,
                    color: context.colors.textPrimary,
                  ),
                  onPressed: () => context.pop(),
                )
                : null,
        title: const Text('My Orders', style: AppTextStyles.heading3),
      ),
      body: Column(
        children: [
          // Filter chips
          Container(
            color: context.colors.background,
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children:
                    _filterTabs.map((filter) {
                      final isSelected = _selectedFilter == filter;
                      return GestureDetector(
                        onTap: () => _applyFilter(filter),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          margin: const EdgeInsets.only(right: 8),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 7,
                          ),
                          decoration: BoxDecoration(
                            color:
                                isSelected
                                    ? AppColors.brandBlue
                                    : context.colors.surface,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color:
                                  isSelected
                                      ? AppColors.brandBlue
                                      : context.colors.border,
                              width: isSelected ? 1.5 : 0.5,
                            ),
                          ),
                          child: Text(
                            filter,
                            style: AppTextStyles.body.copyWith(
                              fontSize: 13,
                              // White on the blue selected pill (readable on both
                              // themes); strong text color otherwise.
                              color:
                                  isSelected
                                      ? Colors.white
                                      : context.colors.textPrimary,
                              fontWeight:
                                  isSelected
                                      ? FontWeight.w700
                                      : FontWeight.w600,
                            ),
                          ),
                        ),
                      );
                    }).toList(),
              ),
            ),
          ),

          // Orders list
          Expanded(
            child:
                state.isLoading
                    ? const _OrdersShimmer()
                    : state.error != null
                    ? _ErrorState(
                      errorType: state.error!,
                      onRetry:
                          () =>
                              ref
                                  .read(ordersListProvider.notifier)
                                  .loadOrders(),
                    )
                    : state.orders.isEmpty
                    ? const _EmptyState()
                    : RefreshIndicator(
                      color: context.colors.primary,
                      backgroundColor: context.colors.surface,
                      onRefresh:
                          () => ref.read(ordersListProvider.notifier).refresh(),
                      child: ListView.builder(
                        controller: _scrollController,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                        itemCount:
                            state.orders.length + (state.isLoadingMore ? 1 : 0),
                        itemBuilder: (context, index) {
                          if (index == state.orders.length) {
                            return const Padding(
                              padding: EdgeInsets.symmetric(vertical: 16),
                              child: Center(child: AppLoader(size: 28)),
                            );
                          }
                          final order = state.orders[index];
                          return _OrderCard(
                            order: order,
                            onTap:
                                () => context.push('/order/${order.id}/detail'),
                            invoiceBusy: _invoicingId == order.id,
                            onInvoice: () => _downloadInvoice(order.id),
                            onBookAgain:
                                () =>
                                    bookAgainFromOrder(context, ref, order.id),
                          );
                        },
                      ),
                    ),
          ),
        ],
      ),
    );
  }
}

class _OrderCard extends StatelessWidget {
  final OrderModel order;
  final VoidCallback onTap;
  final VoidCallback onInvoice;
  final VoidCallback onBookAgain;
  final bool invoiceBusy;

  const _OrderCard({
    required this.order,
    required this.onTap,
    required this.onInvoice,
    required this.onBookAgain,
    this.invoiceBusy = false,
  });

  String _statusLabel(String effective) {
    // Mirrors OrderDetailModel.statusLabel so the history card matches the
    // detail/tracker screens when the facility is mid-processing.
    switch (effective) {
      case 'pending':
        return 'Pending';
      case 'confirmed':
        return 'Confirmed';
      case 'riderassigned':
      case 'rider_assigned':
        return 'Rider Assigned';
      case 'pickupinprogress':
        return 'Pickup in Progress';
      case 'picked_up':
      case 'pickedup':
        return 'Picked Up';
      case 'at_facility':
      case 'atfacility':
        return 'At Facility';
      case 'washing':
        return 'Washing';
      case 'ironing':
        return 'Ironing';
      case 'processing':
      case 'inprocess':
      case 'in_process':
        return 'Processing';
      case 'ready':
      case 'readyfordelivery':
      case 'ready_for_delivery':
        return 'Ready for Delivery';
      case 'out_for_delivery':
      case 'outfordelivery':
        return 'Out for Delivery';
      case 'delivered':
        return 'Delivered';
      case 'cancelled':
        return 'Cancelled';
      default:
        return effective;
    }
  }

  // Maps the effective status to the 5-step mini tracker:
  //   0 Picked · 1 Facility · 2 Processing · 3 Out for delivery · 4 Delivered
  // Returns -1 for pre-pickup (pending/confirmed/rider assigned) so the bar
  // shows as fully empty.
  int _trackerStep(String effective) {
    switch (effective) {
      case 'picked_up':
      case 'pickedup':
        return 0;
      case 'at_facility':
      case 'atfacility':
        return 1;
      case 'washing':
      case 'ironing':
      case 'processing':
      case 'inprocess':
      case 'in_process':
      case 'ready':
      case 'readyfordelivery':
      case 'ready_for_delivery':
        return 2;
      case 'out_for_delivery':
      case 'outfordelivery':
        return 3;
      case 'delivered':
        return 4;
      default:
        return -1;
    }
  }

  String _formatDate(DateTime dt) {
    // UTC from server → device local time for display.
    return DateFormat('d MMM, h:mm a').format(dt.toLocal());
  }

  @override
  Widget build(BuildContext context) {
    final effective = order.effectiveStatus;
    final statusLabel = _statusLabel(effective);
    final step = _trackerStep(effective);
    final isCancelled = effective == 'cancelled';
    final isDelivered = effective == 'delivered';
    final amount = order.amountLabel;
    final hasBill = amount.startsWith('₹');
    final meta = [
      _formatDate(order.createdAt),
      if (order.serviceSummary.isNotEmpty) order.serviceSummary,
      if ((order.careLevelName ?? '').isNotEmpty)
        'Ironing · ${order.careLevelName}',
      if (order.itemCount > 0)
        '${order.itemCount} item${order.itemCount == 1 ? '' : 's'}',
    ].join(' · ');
    final slot =
        order.pickupSlotDisplay.isEmpty
            ? null
            : friendlySlotDisplay(order.pickupSlotDisplay);

    Widget chip() {
      final (bg, fg, border) =
          isDelivered
              ? (
                AppColors.gold.withValues(alpha: .25),
                GoldTones.light,
                AppColors.gold,
              )
              : isCancelled
              ? (
                Colors.white.withValues(alpha: .12),
                const Color(0xFFF3D6D6),
                Colors.white.withValues(alpha: .25),
              )
              : (
                const Color(0xFF5FC9D6).withValues(alpha: .18),
                const Color(0xFFBFF1F6),
                const Color(0xFF5FC9D6).withValues(alpha: .5),
              );
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: border),
        ),
        child: Text(
          isDelivered ? '★ $statusLabel' : statusLabel,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: fg,
          ),
        ),
      );
    }

    Widget smallButton(
      String label,
      VoidCallback onPressed, {
      bool gold = false,
      IconData? icon,
    }) => SizedBox(
      height: 36,
      child: OutlinedButton.icon(
        onPressed: onPressed,
        icon: Icon(icon ?? Icons.replay_rounded, size: 16),
        label: Text(label),
        style: OutlinedButton.styleFrom(
          backgroundColor: gold ? Colors.white : Colors.transparent,
          foregroundColor: gold ? AppColors.primary : Colors.white,
          side: BorderSide(
            color: gold ? AppColors.gold : Colors.white.withValues(alpha: .4),
            width: gold ? 1.5 : 1,
          ),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          // The app theme makes outlined buttons full width; these sit in a
          // row, so size them to their label.
          minimumSize: const Size(0, 36),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          textStyle: const TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: PremiumCard(
        onTap: onTap,
        dimmed: isCancelled,
        padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
        semanticLabel:
            'Order ${order.orderNumber}, $statusLabel, $amount. Open details',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    order.orderNumber,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      letterSpacing: .2,
                      color: GoldTones.light,
                    ),
                  ),
                ),
                Text(
                  amount,
                  style: TextStyle(
                    fontSize: hasBill ? 17 : 12.5,
                    fontWeight: hasBill ? FontWeight.w700 : FontWeight.w600,
                    color: hasBill ? Colors.white : premiumSoft,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                Expanded(
                  child: Text(
                    isDelivered
                        ? 'Delivered'
                        : isCancelled
                        ? 'Cancelled'
                        : statusLabel,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                chip(),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              meta,
              style: const TextStyle(fontSize: 12, color: premiumSoft),
            ),
            if (step < 0 && slot != null && !isDelivered && !isCancelled)
              Text(
                'Pickup $slot',
                style: const TextStyle(fontSize: 12, color: premiumSoft),
              )
            else if (step >= 0 &&
                order.deliveryLabel != null &&
                !isDelivered &&
                !isCancelled)
              Text(
                'Delivery ${order.deliveryLabel}',
                style: const TextStyle(fontSize: 12, color: premiumSoft),
              )
            else if (slot != null && !isDelivered && !isCancelled)
              Text(
                'Pickup $slot',
                style: const TextStyle(fontSize: 12, color: premiumSoft),
              ),
            if (!isCancelled) ...[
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
                                  ? (isDelivered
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
            if (isDelivered || hasBill) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  if (isDelivered)
                    smallButton('Book again', onBookAgain, gold: true),
                  if (isDelivered && hasBill) const SizedBox(width: 8),
                  if (hasBill && !isCancelled)
                    invoiceBusy
                        ? const SizedBox(
                          width: 36,
                          height: 36,
                          child: Padding(
                            padding: EdgeInsets.all(9),
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          ),
                        )
                        : smallButton(
                          'Invoice',
                          onInvoice,
                          icon: Icons.receipt_long_rounded,
                        ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.receipt_long_outlined,
            color: context.colors.textSecondary,
            size: 64,
          ),
          const SizedBox(height: 16),
          Text(
            'No orders yet',
            style: AppTextStyles.heading3.copyWith(
              color: context.colors.textSecondary,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Place your first order to see it here',
            style: AppTextStyles.bodySmall.copyWith(
              color: context.colors.textHint,
            ),
          ),
          const SizedBox(height: 20),
          SizedBox(
            width: 200,
            child: ElevatedButton.icon(
              onPressed: () => context.go('/home'),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('Place First Order'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.brandBlue,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
                textStyle: AppTextStyles.body.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ErrorState extends StatefulWidget {
  final String errorType; // 'connection' or 'server'
  final VoidCallback onRetry;

  const _ErrorState({required this.errorType, required this.onRetry});

  @override
  State<_ErrorState> createState() => _ErrorStateState();
}

class _ErrorStateState extends State<_ErrorState>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _bounceAnim;
  late Animation<double> _fadeAnim;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800),
    );
    _bounceAnim = Tween<double>(
      begin: 0,
      end: 1,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.elasticOut));
    _fadeAnim = Tween<double>(begin: 0, end: 1).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.2, 0.7, curve: Curves.easeOut),
      ),
    );
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isConnection = widget.errorType == 'connection';

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            // Animated illustration
            AnimatedBuilder(
              animation: _controller,
              builder: (context, child) {
                return Transform.scale(scale: _bounceAnim.value, child: child);
              },
              child: SizedBox(
                width: 140,
                height: 140,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    // Outer pulse ring
                    Container(
                      width: 140,
                      height: 140,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: (isConnection ? AppColors.amber : AppColors.red)
                            .withValues(alpha: 0.06),
                      ),
                    ),
                    // Middle ring
                    Container(
                      width: 105,
                      height: 105,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: (isConnection ? AppColors.amber : AppColors.red)
                            .withValues(alpha: 0.1),
                      ),
                    ),
                    // Icon circle
                    Container(
                      width: 72,
                      height: 72,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: (isConnection ? AppColors.amber : AppColors.red)
                            .withValues(alpha: 0.15),
                      ),
                      child: Icon(
                        isConnection
                            ? Icons.wifi_off_rounded
                            : Icons.dns_rounded,
                        color: isConnection ? AppColors.amber : AppColors.red,
                        size: 32,
                      ),
                    ),
                    // Small decorative dot
                    Positioned(
                      top: 18,
                      right: 22,
                      child: Container(
                        width: 12,
                        height: 12,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: (isConnection
                                  ? AppColors.amber
                                  : AppColors.red)
                              .withValues(alpha: 0.3),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 28),

            // Title + subtitle
            FadeTransition(
              opacity: _fadeAnim,
              child: Column(
                children: [
                  Text(
                    isConnection ? 'You\'re Offline' : 'Oops! Server Hiccup',
                    style: AppTextStyles.heading3.copyWith(
                      color: context.colors.textPrimary,
                      fontSize: 20,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    isConnection
                        ? 'Looks like your internet took a break.\nCheck your connection and we\'ll be right back.'
                        : 'Our servers are taking a quick nap.\nDon\'t worry, we\'ll be back shortly.',
                    style: AppTextStyles.bodySmall.copyWith(
                      color: context.colors.textSecondary,
                      height: 1.5,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 28),

                  // Retry button
                  SizedBox(
                    width: 180,
                    child: ElevatedButton(
                      onPressed: widget.onRetry,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.brandBlue,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        elevation: 0,
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(Icons.refresh_rounded, size: 18),
                          const SizedBox(width: 8),
                          Text(
                            'Try Again',
                            style: AppTextStyles.body.copyWith(
                              fontWeight: FontWeight.w600,
                              color: context.colors.background,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                  const SizedBox(height: 12),

                  // Subtle hint
                  Text(
                    isConnection
                        ? 'Pull down to refresh when you\'re back online'
                        : 'Usually resolves in a few seconds',
                    style: AppTextStyles.caption.copyWith(
                      color: context.colors.textHint,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OrdersShimmer extends StatelessWidget {
  const _OrdersShimmer();

  @override
  Widget build(BuildContext context) {
    return ShimmerLoader(
      child: ListView.builder(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        itemCount: 6,
        itemBuilder: (_, __) => const ShimmerOrderCard(),
      ),
    );
  }
}
