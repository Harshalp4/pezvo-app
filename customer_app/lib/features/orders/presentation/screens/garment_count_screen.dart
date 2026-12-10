import 'package:pezvo_app/features/orders/presentation/checkout_nav.dart';
import 'package:flutter/material.dart';
import 'package:pezvo_app/core/widgets/garment_icon.dart';
import 'package:pezvo_app/features/home/presentation/widgets/home_quick_book.dart'
    show serviceIcon;
import 'package:pezvo_app/core/widgets/loading_overlay.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:pezvo_app/core/constants/app_colors.dart';
import 'package:pezvo_app/core/constants/app_text_styles.dart';
import 'package:pezvo_app/core/widgets/pezvo_button.dart';
import 'package:pezvo_app/features/orders/presentation/providers/create_order_provider.dart';
import 'package:pezvo_app/features/services/data/services_repository.dart';
import 'package:pezvo_app/features/services/domain/models/fallback_services.dart';
import 'package:pezvo_app/features/services/domain/models/garment_type_model.dart';
import 'package:pezvo_app/features/services/domain/models/service_model.dart';
import 'package:pezvo_app/core/theme/app_color_scheme.dart';

// ── View mode ────────────────────────────────────────────────────────────────

enum CartViewMode { list, grid }

const _viewModeKey = 'cart_view_mode';

final cartViewModeProvider =
    StateNotifierProvider<CartViewModeNotifier, CartViewMode>((ref) {
      return CartViewModeNotifier();
    });

class CartViewModeNotifier extends StateNotifier<CartViewMode> {
  // Grid is the default — it reads as a visual catalogue and is easier to scan
  // than a dense list. (index 1 = grid)
  CartViewModeNotifier() : super(CartViewMode.grid) {
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final index = prefs.getInt(_viewModeKey) ?? CartViewMode.grid.index;
    if (index >= 0 && index < CartViewMode.values.length) {
      state = CartViewMode.values[index];
    }
  }

  Future<void> setMode(CartViewMode mode) async {
    state = mode;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_viewModeKey, mode.index);
  }
}

// ── Emoji helpers ──────────────────────────────────────────────────────────

// ── Main screen ─────────────────────────────────────────────────────────────

class GarmentCountScreen extends ConsumerStatefulWidget {
  const GarmentCountScreen({super.key});

  @override
  ConsumerState<GarmentCountScreen> createState() => _GarmentCountScreenState();
}

class _GarmentCountScreenState extends ConsumerState<GarmentCountScreen> {
  final ScrollController _scrollController = ScrollController();
  final GlobalKey _listKey = GlobalKey();
  final Map<String, GlobalKey> _sectionKeys = {};
  List<String> _orderedIds = const [];
  int _activeIndex = 0;
  // True while a tap-driven jump animates, so scroll-tracking doesn't fight it.
  bool _isJumping = false;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  GlobalKey _keyFor(String id) =>
      _sectionKeys.putIfAbsent(id, () => GlobalKey());

  // As the user scrolls, highlight the chip for whichever service section
  // currently sits just below the sticky tab bar.
  void _onScroll() {
    if (_isJumping || _orderedIds.isEmpty) return;
    final listCtx = _listKey.currentContext;
    if (listCtx == null) return;
    final listBox = listCtx.findRenderObject() as RenderBox?;
    if (listBox == null) return;
    final lineY = listBox.localToGlobal(Offset.zero).dy + 12;
    var active = 0;
    for (var i = 0; i < _orderedIds.length; i++) {
      final ctx = _sectionKeys[_orderedIds[i]]?.currentContext;
      if (ctx == null) continue;
      final box = ctx.findRenderObject() as RenderBox?;
      if (box == null) continue;
      if (box.localToGlobal(Offset.zero).dy <= lineY) active = i;
    }
    if (active != _activeIndex) setState(() => _activeIndex = active);
  }

  Future<void> _jumpToSection(int index) async {
    if (index < 0 || index >= _orderedIds.length) return;
    final ctx = _sectionKeys[_orderedIds[index]]?.currentContext;
    if (ctx == null) return;
    setState(() {
      _activeIndex = index;
      _isJumping = true;
    });
    await Scrollable.ensureVisible(
      ctx,
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeInOut,
      alignment: 0.0,
    );
    if (mounted) _isJumping = false;
  }

  @override
  Widget build(BuildContext context) {
    final flowState = ref.watch(createOrderFlowProvider);
    final notifier = ref.read(createOrderFlowProvider.notifier);
    final viewMode = ref.watch(cartViewModeProvider);
    final viewNotifier = ref.read(cartViewModeProvider.notifier);
    final regularServices =
        flowState.selectedServices.where((s) => !s.hasTreatments).toList();
    final treatmentServices =
        flowState.selectedServices.where((s) => s.hasTreatments).toList();
    final orderedServices = [...treatmentServices, ...regularServices];
    _orderedIds = orderedServices.map((s) => s.id).toList();

    final totalPcs = flowState.totalItemCount;
    final subtotal = flowState.subtotal;
    final hasMinItems = flowState.hasEnoughItems;
    // Coin redemption is opt-in and chosen on the order summary screen, so the
    // cart no longer applies coins here.

    return Scaffold(
      backgroundColor: context.colors.background,
      appBar: AppBar(
        backgroundColor: context.colors.background,
        elevation: 0,
        leading: IconButton(
          icon: Icon(
            Icons.arrow_back_ios_new_rounded,
            color: context.colors.textPrimary,
            size: 20,
          ),
          onPressed: () => context.pop(),
        ),
        title: const Text('Your Cart', style: AppTextStyles.heading3),
        titleSpacing: 0,
        actions: [
          // Grid / list view toggle. Adding & switching services now lives in
          // the sticky tab bar + the "Add more services" button at the bottom,
          // so the old top-right "Services" pill has been removed.
          _ViewModeToggle(current: viewMode, onChanged: viewNotifier.setMode),
          const SizedBox(width: 14),
        ],
      ),
      body: Column(
        children: [
          // Sticky service tabs — tap to jump to a service, with live counts.
          if (orderedServices.isNotEmpty)
            _ServiceTabBar(
              services: orderedServices,
              garmentCounts: flowState.garmentCounts,
              activeIndex: _activeIndex,
              onTap: _jumpToSection,
            ),
          Expanded(
            // A non-lazy scroll view so EVERY service section is laid out and
            // keyed. That's what lets tapping a chip jump straight to a section
            // via Scrollable.ensureVisible — a lazy ListView wouldn't have built
            // the off-screen sections yet. Service counts are small, so eager
            // layout is cheap.
            child: SingleChildScrollView(
              key: _listKey,
              controller: _scrollController,
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Treatment-based services
                  ...treatmentServices.map((service) {
                    int itemCount = 0;
                    double serviceTotal = 0;
                    String treatmentLabel = '';
                    for (final g in service.garmentTypes) {
                      final key = '${service.id}_${g.id}';
                      final qty = flowState.garmentCounts[key] ?? 0;
                      if (qty > 0) {
                        itemCount += qty;
                        final basePrice = flowState.priceOf(service, g);
                        final treatmentId = flowState.treatmentSelections[key];
                        final treatment =
                            treatmentId != null
                                ? service.treatments.cast<dynamic>().firstWhere(
                                  (t) => t.id == treatmentId,
                                  orElse: () => null,
                                )
                                : null;
                        final multiplier = treatment?.priceMultiplier ?? 1.0;
                        serviceTotal += basePrice * multiplier * qty;
                        if (treatment != null && treatmentLabel.isEmpty) {
                          treatmentLabel = ' \u{00B7} ${treatment.name}';
                        }
                      }
                    }

                    return Column(
                      key: _keyFor(service.id),
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                          child: Text(
                            '${service.label}$treatmentLabel'.toUpperCase(),
                            style: TextStyle(
                              color: context.colors.textHint,
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              letterSpacing: 0.6,
                            ),
                          ),
                        ),
                        GestureDetector(
                          onTap:
                              () => context.push(
                                '/order/treatment/${service.id}/types',
                              ),
                          child: Container(
                            margin: const EdgeInsets.symmetric(horizontal: 14),
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: context.colors.surface,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color:
                                    itemCount > 0
                                        ? context.colors.primary
                                        : context.colors.border,
                                width: itemCount > 0 ? 1.5 : 0.5,
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  serviceIcon(service.name),
                                  size: 24,
                                  color: context.colors.primary,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        service.label,
                                        style: TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w600,
                                          color: context.colors.textPrimary,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        itemCount > 0
                                            ? '$itemCount item${itemCount == 1 ? '' : 's'} \u{00B7} \u{20B9}${serviceTotal.toStringAsFixed(0)}'
                                            : 'Tap to select items & treatment',
                                        style: TextStyle(
                                          fontSize: 12,
                                          color:
                                              itemCount > 0
                                                  ? AppColors.green
                                                  : context
                                                      .colors
                                                      .textSecondary,
                                          fontWeight:
                                              itemCount > 0
                                                  ? FontWeight.w500
                                                  : FontWeight.w400,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Icon(
                                  Icons.chevron_right_rounded,
                                  color: context.colors.primary,
                                  size: 22,
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                      ],
                    );
                  }),

                  // Regular services (view-mode aware)
                  ...regularServices.map(
                    (service) => _ServiceSection(
                      key: _keyFor(service.id),
                      service: service,
                      garmentCounts: flowState.garmentCounts,
                      careLevel: flowState.careLevels[service.id],
                      viewMode: viewMode,
                      onIncrement:
                          (id) => notifier.incrementGarment(
                            serviceId: service.id,
                            garmentTypeId: id,
                          ),
                      onDecrement:
                          (id) => notifier.decrementGarment(
                            serviceId: service.id,
                            garmentTypeId: id,
                          ),
                    ),
                  ),

                  // Summary card
                  if (totalPcs > 0) ...[
                    const SizedBox(height: 8),
                    _SummaryCard(
                      totalPcs: totalPcs,
                      subtotal: subtotal,
                      coinsRedeemed: 0,
                      coinValue: 0,
                    ),
                  ],

                  const SizedBox(height: 100),
                ],
              ),
            ),
          ),
          _BottomBar(
            hasMinItems: hasMinItems,
            totalPcs: totalPcs,
            onAddService: () => _showEditServicesSheet(context, ref),
            onNext: () => continueAfterItems(context, ref),
          ),
        ],
      ),
    );
  }
}

// ── View mode toggle ────────────────────────────────────────────────────────

class _ViewModeToggle extends StatelessWidget {
  final CartViewMode current;
  final ValueChanged<CartViewMode> onChanged;

  const _ViewModeToggle({required this.current, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: context.colors.surfaceLight,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _toggleIcon(CartViewMode.list, Icons.view_list_rounded),
          _toggleIcon(CartViewMode.grid, Icons.grid_view_rounded),
        ],
      ),
    );
  }

  Widget _toggleIcon(CartViewMode mode, IconData icon) {
    final isActive = current == mode;
    return GestureDetector(
      onTap: () => onChanged(mode),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.all(5),
        decoration: BoxDecoration(
          color: isActive ? AppColors.primary : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Icon(
          icon,
          size: 16,
          color: isActive ? Colors.white : AppColors.textHint,
        ),
      ),
    );
  }
}

// ── Sticky service tab bar ──────────────────────────────────────────────────

class _ServiceTabBar extends StatefulWidget {
  final List<ServiceModel> services;
  final Map<String, int> garmentCounts;
  final int activeIndex;
  final void Function(int) onTap;

  const _ServiceTabBar({
    required this.services,
    required this.garmentCounts,
    required this.activeIndex,
    required this.onTap,
  });

  @override
  State<_ServiceTabBar> createState() => _ServiceTabBarState();
}

class _ServiceTabBarState extends State<_ServiceTabBar> {
  final ScrollController _sc = ScrollController();
  final Map<int, GlobalKey> _chipKeys = {};

  @override
  void didUpdateWidget(covariant _ServiceTabBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Keep the active chip visible as the user scrolls the list.
    if (oldWidget.activeIndex != widget.activeIndex) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final ctx = _chipKeys[widget.activeIndex]?.currentContext;
        if (ctx != null) {
          Scrollable.ensureVisible(
            ctx,
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOut,
            alignment: 0.5,
            alignmentPolicy: ScrollPositionAlignmentPolicy.explicit,
          );
        }
      });
    }
  }

  @override
  void dispose() {
    _sc.dispose();
    super.dispose();
  }

  int _count(ServiceModel s) {
    var total = 0;
    for (final g in s.garmentTypes) {
      total += widget.garmentCounts['${s.id}_${g.id}'] ?? 0;
    }
    return total;
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        // Blend with the page instead of a stark white patch on the beige body.
        color: context.colors.background,
        border: Border(
          bottom: BorderSide(color: context.colors.border, width: 0.5),
        ),
      ),
      child: SingleChildScrollView(
        controller: _sc,
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            for (var i = 0; i < widget.services.length; i++) ...[
              if (i > 0) const SizedBox(width: 8),
              _buildChip(context, i),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildChip(BuildContext context, int i) {
    final service = widget.services[i];
    final active = i == widget.activeIndex;
    final count = _count(service);
    const gold = AppColors.gold;
    const goldInk = AppColors.goldInk;
    return GestureDetector(
      key: _chipKeys.putIfAbsent(i, () => GlobalKey()),
      onTap: () => widget.onTap(i),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: active ? gold : context.colors.surfaceLight,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: active ? gold : context.colors.border,
            width: 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(serviceIcon(service.name), size: 16),
            const SizedBox(width: 6),
            Text(
              service.label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: active ? goldInk : context.colors.textPrimary,
              ),
            ),
            if (count > 0) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                  // Active chip is gold → use a dark pill; inactive → gold pill.
                  color: active ? goldInk : gold,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '$count',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: active ? Colors.white : goldInk,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// ── Summary card ────────────────────────────────────────────────────────────

class _SummaryCard extends StatelessWidget {
  final int totalPcs;
  final double subtotal;
  final int coinsRedeemed;
  final double coinValue;

  const _SummaryCard({
    required this.totalPcs,
    required this.subtotal,
    required this.coinsRedeemed,
    required this.coinValue,
  });

  @override
  Widget build(BuildContext context) {
    final total = subtotal - coinValue;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 14),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.colors.primary.withOpacity(0.04),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: context.colors.primary, width: 1),
      ),
      child: Column(
        children: [
          _row(
            'Subtotal ($totalPcs items)',
            '\u{20B9}${subtotal.toStringAsFixed(0)}',
            context.colors.textPrimary,
          ),
          const SizedBox(height: 6),
          if (coinsRedeemed > 0) ...[
            _row(
              'Coins redeemed (-$coinsRedeemed)',
              '-\u{20B9}${coinValue.toStringAsFixed(0)}',
              AppColors.green,
            ),
            const SizedBox(height: 6),
          ],
          _row('Delivery', 'FREE', AppColors.green),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.only(top: 8),
            decoration: BoxDecoration(
              border: Border(
                top: BorderSide(color: context.colors.border, width: 1.5),
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Total',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: context.colors.textPrimary,
                  ),
                ),
                Text(
                  '\u{20B9}${total.toStringAsFixed(0)}',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: context.colors.primary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(String label, String value, Color valueColor) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: valueColor,
          ),
        ),
      ],
    );
  }
}

// ── Edit Services bottom sheet ──────────────────────────────────────────────

void _showEditServicesSheet(BuildContext context, WidgetRef ref) {
  showModalBottomSheet(
    context: context,
    backgroundColor: context.colors.surface,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder:
        (_) => DraggableScrollableSheet(
          initialChildSize: 0.7,
          maxChildSize: 0.9,
          minChildSize: 0.4,
          expand: false,
          builder:
              (context, sc) =>
                  _EditServicesSheet(scrollController: sc, parentRef: ref),
        ),
  );
}

class _EditServicesSheet extends ConsumerWidget {
  final ScrollController scrollController;
  final WidgetRef parentRef;
  const _EditServicesSheet({
    required this.scrollController,
    required this.parentRef,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final flowState = ref.watch(createOrderFlowProvider);
    final notifier = ref.read(createOrderFlowProvider.notifier);
    final selectedIds = flowState.selectedServices.map((s) => s.id).toSet();
    final servicesAsync = ref.watch(_allServicesProvider);

    return Column(
      children: [
        const SizedBox(height: 8),
        Container(
          width: 40,
          height: 4,
          decoration: BoxDecoration(
            color: context.colors.textHint,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Row(
            children: [
              Icon(Icons.edit_rounded, color: context.colors.primary, size: 18),
              const SizedBox(width: 8),
              Text(
                'Edit Services',
                style: AppTextStyles.heading3.copyWith(fontSize: 16),
              ),
              const Spacer(),
              Text(
                '${selectedIds.length} selected',
                style: AppTextStyles.caption.copyWith(
                  color: context.colors.textSecondary,
                ),
              ),
            ],
          ),
        ),
        Divider(color: context.colors.divider, height: 1),
        Expanded(
          child: servicesAsync.when(
            loading:
                () => const Center(
                  child: AppLoader(message: 'Loading services…'),
                ),
            error:
                (_, __) => Center(
                  child: Text(
                    'Could not load services',
                    style: AppTextStyles.body.copyWith(
                      color: context.colors.textSecondary,
                    ),
                  ),
                ),
            data:
                (services) => ListView.builder(
                  controller: scrollController,
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  itemCount: services.length,
                  itemBuilder: (context, index) {
                    final service = services[index];
                    final isSelected = selectedIds.contains(service.id);
                    return GestureDetector(
                      onTap: () => notifier.toggleService(service),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 10,
                        ),
                        color:
                            isSelected
                                ? context.colors.primary.withOpacity(0.05)
                                : Colors.transparent,
                        child: Row(
                          children: [
                            AnimatedContainer(
                              duration: const Duration(milliseconds: 150),
                              width: 22,
                              height: 22,
                              decoration: BoxDecoration(
                                color:
                                    isSelected
                                        ? AppColors.brandBlue
                                        : Colors.transparent,
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                  color:
                                      isSelected
                                          ? AppColors.brandBlue
                                          : context.colors.textHint,
                                  width: 1.5,
                                ),
                              ),
                              child:
                                  isSelected
                                      ? Icon(
                                        Icons.check_rounded,
                                        size: 14,
                                        color: context.colors.background,
                                      )
                                      : null,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    service.label,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w500,
                                      color:
                                          isSelected
                                              ? context.colors.textPrimary
                                              : context.colors.textSecondary,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'From \u{20B9}${service.pricePerPiece.toStringAsFixed(0)}',
                                    style: TextStyle(
                                      color: context.colors.textHint,
                                      fontSize: 10,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
          ),
        ),
        Container(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          decoration: BoxDecoration(
            border: Border(
              top: BorderSide(color: context.colors.border, width: 0.5),
            ),
          ),
          child: SizedBox(
            width: double.infinity,
            child: PezvoButton(
              label: 'Done',
              height: 44,
              onPressed:
                  selectedIds.isNotEmpty ? () => Navigator.pop(context) : null,
            ),
          ),
        ),
      ],
    );
  }
}

final _allServicesProvider = FutureProvider<List<ServiceModel>>((ref) async {
  final repo = ref.watch(servicesRepositoryProvider);
  final result = await repo.getServices();
  if (result.success && result.data != null && result.data!.isNotEmpty)
    return result.data!;
  return kFallbackServices;
});

// ── Service section — switches between list / grid / compact ────────────────

class _ServiceSection extends StatelessWidget {
  final ServiceModel service;
  final Map<String, int> garmentCounts;
  // Chosen care level code for this service (null = its default / none).
  final String? careLevel;
  final CartViewMode viewMode;
  final void Function(String) onIncrement;
  final void Function(String) onDecrement;

  const _ServiceSection({
    super.key,
    required this.service,
    required this.garmentCounts,
    this.careLevel,
    required this.viewMode,
    required this.onIncrement,
    required this.onDecrement,
  });

  @override
  Widget build(BuildContext context) {
    final sorted = List<GarmentTypeModel>.from(service.garmentTypes)
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
          child: Text(
            service.label.toUpperCase(),
            style: TextStyle(
              color: context.colors.textHint,
              fontSize: 11,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.6,
            ),
          ),
        ),
        if (viewMode == CartViewMode.list) _buildListView(context, sorted),
        if (viewMode == CartViewMode.grid) _buildGridView(sorted),
        const SizedBox(height: 8),
      ],
    );
  }

  // ── LIST VIEW ──
  Widget _buildListView(BuildContext context, List<GarmentTypeModel> sorted) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: context.colors.cardBorder, width: 0.5),
      ),
      child: Column(
        children: [
          for (var i = 0; i < sorted.length; i++) ...[
            _GarmentRow(
              garment: sorted[i],
              count: garmentCounts['${service.id}_${sorted[i].id}'] ?? 0,
              pricePerPiece: service.priceAt(sorted[i], careLevel),
              basePrice: service.pricePerPiece,
              onIncrement: () => onIncrement(sorted[i].id),
              onDecrement: () => onDecrement(sorted[i].id),
            ),
            if (i < sorted.length - 1)
              Divider(height: 0.5, color: context.colors.divider, indent: 14),
          ],
        ],
      ),
    );
  }

  // ── GRID VIEW ──
  Widget _buildGridView(List<GarmentTypeModel> sorted) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Wrap(
        spacing: 10,
        runSpacing: 10,
        children:
            sorted.map((garment) {
              final count = garmentCounts['${service.id}_${garment.id}'] ?? 0;
              final price = service.priceAt(garment, careLevel);
              final isPremium = price > service.pricePerPiece;
              return _GarmentGridTile(
                garment: garment,
                count: count,
                price: price,
                isPremium: isPremium,
                onIncrement: () => onIncrement(garment.id),
                onDecrement: () => onDecrement(garment.id),
              );
            }).toList(),
      ),
    );
  }
}

// ── LIST VIEW: Garment row (original) ───────────────────────────────────────

class _GarmentRow extends StatelessWidget {
  final GarmentTypeModel garment;
  final int count;
  final double pricePerPiece;
  final double basePrice;
  final VoidCallback onIncrement;
  final VoidCallback onDecrement;

  const _GarmentRow({
    required this.garment,
    required this.count,
    required this.pricePerPiece,
    required this.basePrice,
    required this.onIncrement,
    required this.onDecrement,
  });

  @override
  Widget build(BuildContext context) {
    final isZero = count == 0;
    final isPremium = pricePerPiece > basePrice;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          GarmentIcon(name: garment.name, size: 32),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              garment.name,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: context.colors.textPrimary,
              ),
            ),
          ),
          Text(
            '\u{20B9}${pricePerPiece.toStringAsFixed(0)}',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: isPremium ? AppColors.gold : context.colors.textSecondary,
            ),
          ),
          const SizedBox(width: 14),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              GestureDetector(
                onTap: isZero ? null : onDecrement,
                child: Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    color: context.colors.surface,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: context.colors.cardBorder,
                      width: 1.5,
                    ),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    '\u{2212}',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color:
                          isZero
                              ? context.colors.textHint
                              : context.colors.primary,
                    ),
                  ),
                ),
              ),
              SizedBox(
                width: 28,
                child: Text(
                  count.toString(),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: context.colors.textPrimary,
                  ),
                ),
              ),
              GestureDetector(
                onTap: onIncrement,
                child: Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    color: context.colors.primary,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  alignment: Alignment.center,
                  child: const Text(
                    '+',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ── GRID VIEW: Garment tile ─────────────────────────────────────────────────

class _GarmentGridTile extends StatelessWidget {
  final GarmentTypeModel garment;
  final int count;
  final double price;
  final bool isPremium;
  final VoidCallback onIncrement;
  final VoidCallback onDecrement;

  const _GarmentGridTile({
    required this.garment,
    required this.count,
    required this.price,
    required this.isPremium,
    required this.onIncrement,
    required this.onDecrement,
  });

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.of(context).size.width;
    final tileWidth = (screenWidth - 14 * 2 - 10) / 2;
    final isZero = count == 0;
    final hasItems = count > 0;

    return Container(
      width: tileWidth,
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 10),
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: hasItems ? context.colors.primary : context.colors.cardBorder,
          width: hasItems ? 1.5 : 0.5,
        ),
      ),
      child: Column(
        children: [
          GarmentIcon(name: garment.name, size: 48),
          const SizedBox(height: 8),
          Text(
            garment.name,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: context.colors.textPrimary,
            ),
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 4),
          Text(
            '\u{20B9}${price.toStringAsFixed(0)}',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: isPremium ? AppColors.gold : context.colors.textSecondary,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              GestureDetector(
                onTap: isZero ? null : onDecrement,
                child: Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: context.colors.surface,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: context.colors.cardBorder,
                      width: 1.5,
                    ),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    '\u{2212}',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color:
                          isZero
                              ? context.colors.textHint
                              : context.colors.primary,
                    ),
                  ),
                ),
              ),
              SizedBox(
                width: 34,
                child: Text(
                  count.toString(),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color:
                        hasItems
                            ? context.colors.primary
                            : context.colors.textPrimary,
                  ),
                ),
              ),
              GestureDetector(
                onTap: onIncrement,
                child: Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: context.colors.primary,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  alignment: Alignment.center,
                  child: const Text(
                    '+',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ── Bottom bar ──────────────────────────────────────────────────────────────

class _BottomBar extends StatefulWidget {
  final bool hasMinItems;
  final int totalPcs;
  final VoidCallback onAddService;
  final VoidCallback onNext; // navigate to slot selection (always provided)
  const _BottomBar({
    required this.hasMinItems,
    required this.totalPcs,
    required this.onAddService,
    required this.onNext,
  });

  @override
  State<_BottomBar> createState() => _BottomBarState();
}

class _BottomBarState extends State<_BottomBar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 240),
    );
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  // Under the minimum: nudge the customer instead of silently doing nothing.
  void _nudge() {
    final needMore = 3 - widget.totalPcs;
    _pulse.forward(from: 0).then((_) {
      if (mounted) _pulse.reverse();
    });
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            needMore == 1
                ? 'Add 1 more item to continue (min 3)'
                : 'Add $needMore more items to continue (min 3)',
          ),
          duration: const Duration(seconds: 2),
          behavior: SnackBarBehavior.floating,
          backgroundColor: AppColors.brandBlueDark,
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final hasMinItems = widget.hasMinItems;
    final totalPcs = widget.totalPcs;
    final onAddService = widget.onAddService;
    final onNext = widget.onNext;
    final needMore = 3 - totalPcs;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
      decoration: BoxDecoration(
        color: context.colors.surface,
        border: Border(
          top: BorderSide(color: context.colors.border, width: 0.5),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (totalPcs == 0)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: AppColors.green.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: AppColors.green.withValues(alpha: 0.35),
                    width: 0.8,
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.verified_outlined,
                      color: AppColors.green,
                      size: 16,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Skip item counting. Your rider will count and confirm everything at pickup.',
                        style: AppTextStyles.caption.copyWith(
                          color: context.colors.textPrimary,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              )
            else if (!hasMinItems)
              ScaleTransition(
                scale: Tween<double>(begin: 1.0, end: 1.05).animate(
                  CurvedAnimation(parent: _pulse, curve: Curves.easeOut),
                ),
                child: Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.amber.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: AppColors.amber.withOpacity(0.35),
                      width: 0.8,
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.info_outline_rounded,
                        color: AppColors.amber,
                        size: 16,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          needMore == 1
                              ? 'Add 1 more item to place this order (min 3).'
                              : 'Add $needMore more items to place this order (min 3).',
                          style: AppTextStyles.caption.copyWith(
                            color: context.colors.textPrimary,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                      Text(
                        '$totalPcs/3',
                        style: AppTextStyles.caption.copyWith(
                          color: AppColors.amber,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            _AddServiceButton(onTap: onAddService),
            const SizedBox(height: 9),
            GestureDetector(
              // Always tappable: when under the minimum, nudge instead of
              // navigating so the greyed button never feels "dead".
              onTap: hasMinItems ? onNext : _nudge,
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 12),
                decoration: BoxDecoration(
                  gradient:
                      hasMinItems
                          ? const LinearGradient(
                            colors: [
                              AppColors.brandBlue,
                              AppColors.brandBlueDark,
                            ],
                          )
                          : null,
                  color: hasMinItems ? null : context.colors.textHint,
                  borderRadius: BorderRadius.circular(12),
                  boxShadow:
                      hasMinItems
                          ? [
                            BoxShadow(
                              color: AppColors.brandBlue.withOpacity(0.25),
                              blurRadius: 14,
                              offset: const Offset(0, 4),
                            ),
                          ]
                          : null,
                ),
                child: Text(
                  'Select Pickup Slot \u{2192}',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color:
                        hasMinItems
                            ? Colors.white
                            : Colors.white.withOpacity(0.7),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ── Add-more-services button (bottom, coral) ────────────────────────────────

class _AddServiceButton extends StatelessWidget {
  final VoidCallback onTap;
  const _AddServiceButton({required this.onTap});

  @override
  Widget build(BuildContext context) {
    const accent = AppColors.gold;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: accent.withOpacity(0.12),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: accent.withOpacity(0.5), width: 1.2),
        ),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: accent,
                borderRadius: BorderRadius.circular(10),
                boxShadow: [
                  BoxShadow(
                    color: accent.withOpacity(0.4),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              alignment: Alignment.center,
              child: const Icon(
                Icons.add_rounded,
                color: AppColors.goldInk,
                size: 22,
              ),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Add more services',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                      color: context.colors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    'Wash & Fold \u{00B7} Steam Iron \u{00B7} Shoe Care & more',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      color: context.colors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: accent, size: 22),
          ],
        ),
      ),
    );
  }
}
