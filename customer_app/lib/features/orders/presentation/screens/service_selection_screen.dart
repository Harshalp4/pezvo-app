import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:pezvo_app/features/home/presentation/widgets/home_quick_book.dart'
    show serviceIcon;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:pezvo_app/core/constants/app_colors.dart';
import 'package:pezvo_app/core/constants/app_text_styles.dart';
import 'package:pezvo_app/core/widgets/shimmer_loader.dart';
import 'package:pezvo_app/features/orders/presentation/checkout_nav.dart';
import 'package:pezvo_app/features/orders/presentation/providers/create_order_provider.dart';
import 'package:pezvo_app/features/orders/presentation/widgets/pricing_choice.dart';
import 'package:pezvo_app/features/services/data/services_repository.dart';
import 'package:pezvo_app/features/services/domain/models/fallback_services.dart';
import 'package:pezvo_app/features/services/domain/models/service_model.dart';
import '../../../offers/presentation/widgets/corner_sash.dart';
import '../../../offers/presentation/widgets/offer_ribbon_bar.dart';
import 'package:pezvo_app/core/theme/app_color_scheme.dart';

// ─── Category filter ──────────────────────────────────────────────────────────

const _categories = ['All', 'Clothes', 'Home linen', 'Specialty'];

// ─── Main screen ──────────────────────────────────────────────────────────────

class ServiceSelectionScreen extends ConsumerStatefulWidget {
  /// Opened from the Order Summary's "Add items" button: the customer has
  /// already chosen to itemise, so don't ask how to price it again.
  final bool itemsOnly;
  const ServiceSelectionScreen({super.key, this.itemsOnly = false});

  @override
  ConsumerState<ServiceSelectionScreen> createState() =>
      _ServiceSelectionScreenState();
}

class _ServiceSelectionScreenState
    extends ConsumerState<ServiceSelectionScreen> {
  String _activeCategory = 'All';

  @override
  Widget build(BuildContext context) {
    final servicesAsync = ref.watch(bookableServicesProvider);
    final flowState = ref.watch(createOrderFlowProvider);
    final flowNotifier = ref.read(createOrderFlowProvider.notifier);
    final selectedIds = flowState.selectedServices.map((s) => s.id).toSet();

    return Scaffold(
      backgroundColor: context.colors.background,
      appBar: AppBar(
        backgroundColor: context.colors.background,
        elevation: 0,
        automaticallyImplyLeading: false,
        leading:
            Navigator.of(context).canPop()
                ? IconButton(
                  icon: Icon(
                    Icons.arrow_back_ios_new_rounded,
                    color: context.colors.textPrimary,
                    size: 20,
                  ),
                  onPressed: () => context.pop(),
                )
                : null,
        title: Text(
          'Select Services',
          style: AppTextStyles.heading3.copyWith(
            color: context.colors.textPrimary,
          ),
        ),
        titleSpacing: Navigator.of(context).canPop() ? 0 : 16,
        actions: [
          if (flowState.selectedServices.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(right: 14),
              child: Center(
                child: Text(
                  '${flowState.selectedServices.length} selected',
                  style: TextStyle(
                    color: context.colors.primary,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 8),
          const OfferRibbonBar(
            screen: 'services',
            margin: EdgeInsets.symmetric(horizontal: 14),
          ),

          // Category tabs (matching mockup tab-row style)
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: context.colors.border, width: 0.5),
            ),
            child: Row(
              children:
                  _categories.map((cat) {
                    final active = _activeCategory == cat;
                    return Expanded(
                      child: GestureDetector(
                        onTap: () => setState(() => _activeCategory = cat),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          decoration: BoxDecoration(
                            color:
                                active
                                    ? context.colors.primary
                                    : context.colors.background,
                            borderRadius: BorderRadius.circular(9),
                          ),
                          child: Text(
                            cat,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color:
                                  active
                                      ? Colors.white
                                      : context.colors.textSecondary,
                            ),
                          ),
                        ),
                      ),
                    );
                  }).toList(),
            ),
          ),

          // Services grid — 2-column matching mockup svc-grid
          Expanded(
            child: servicesAsync.when(
              loading: () => const _ServicesShimmer(),
              error:
                  (e, _) => Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.error_outline,
                          color: context.colors.textSecondary,
                          size: 48,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Failed to load services',
                          style: AppTextStyles.body.copyWith(
                            color: context.colors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
              data: (services) {
                final grouped = _groupServices(services, _activeCategory);
                return ListView.builder(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  itemCount: grouped.length,
                  itemBuilder: (context, index) {
                    final entry = grouped[index];
                    if (entry is _SectionHeaderData) {
                      return Padding(
                        padding: EdgeInsets.fromLTRB(
                          16,
                          index == 0 ? 2 : 14,
                          16,
                          8,
                        ),
                        child: Text(
                          entry.title,
                          style: TextStyle(
                            color: context.colors.textHint,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.6,
                          ),
                        ),
                      );
                    }
                    if (entry is _ServiceGridRow) {
                      return Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        child: Row(
                          children: [
                            for (var i = 0; i < entry.services.length; i++) ...[
                              if (i > 0) const SizedBox(width: 8),
                              Expanded(
                                child: OfferServiceSash(
                                  serviceId: entry.services[i].id,
                                  radius: 14,
                                  child: _ServiceGridCard(
                                    service: entry.services[i],
                                    isSelected: selectedIds.contains(
                                      entry.services[i].id,
                                    ),
                                    onTap:
                                        () => flowNotifier.toggleService(
                                          entry.services[i],
                                        ),
                                  ),
                                ),
                              ),
                            ],
                            if (entry.services.length == 1) ...[
                              const SizedBox(width: 8),
                              const Expanded(child: SizedBox()),
                            ],
                          ],
                        ),
                      );
                    }
                    return const SizedBox.shrink();
                  },
                );
              },
            ),
          ),

          // Bottom bar
          _BottomBar(
            itemsOnly: widget.itemsOnly,
            selectedCount: flowState.selectedServices.length,
            // Primary: skip items, book pickup straight away.
            // Rider counts at pickup: services are optional (the rider tags
            // them), so this path never needs a selection. Goes back to the
            // summary when a time + address are already chosen.
            onBookPickup: () => continueAfterItems(context, ref),
            // Secondary: add items now for an exact estimate (existing path).
            onAddItems:
                flowState.selectedServices.isEmpty
                    ? null
                    : () {
                      final treatmentServices =
                          flowState.selectedServices
                              .where((s) => s.hasTreatments)
                              .toList();
                      if (treatmentServices.isNotEmpty) {
                        context.push(
                          '/order/treatment/${treatmentServices.first.id}/types',
                        );
                      } else {
                        context.push('/order/garments');
                      }
                    },
          ),
        ],
      ),
    );
  }
}

// ─── Grouping logic — produces section headers + 2-column grid rows ──────────

abstract class _ListItem {}

class _SectionHeaderData extends _ListItem {
  final String title;
  _SectionHeaderData(this.title);
}

class _ServiceGridRow extends _ListItem {
  final List<ServiceModel> services;
  _ServiceGridRow(this.services);
}

List<_ListItem> _groupServices(List<ServiceModel> services, String category) {
  final items = <_ListItem>[];

  void addServicesAsGrid(String title, List<ServiceModel> svcList) {
    if (svcList.isEmpty) return;
    items.add(_SectionHeaderData(title));
    for (var i = 0; i < svcList.length; i += 2) {
      final row = svcList.sublist(i, (i + 2).clamp(0, svcList.length));
      items.add(_ServiceGridRow(row));
    }
  }

  if (category == 'All') {
    final clothes = services.where((s) => s.category == 'clothes').toList();
    final homeLinen =
        services.where((s) => s.category == 'home_linen').toList();
    final specialty = services.where((s) => s.category == 'specialty').toList();

    addServicesAsGrid('CLOTHES', clothes);
    addServicesAsGrid('HOME LINEN', homeLinen);
    addServicesAsGrid('SPECIALTY', specialty);
  } else {
    final catKey =
        {
          'Clothes': 'clothes',
          'Home linen': 'home_linen',
          'Specialty': 'specialty',
        }[category];
    final filtered = services.where((s) => s.category == catKey).toList();
    for (var i = 0; i < filtered.length; i += 2) {
      final row = filtered.sublist(i, (i + 2).clamp(0, filtered.length));
      items.add(_ServiceGridRow(row));
    }
  }
  return items;
}

// ─── Services provider ──────────────────────────────────────────────────────

/// Bookable services (API, falling back to the built-in list). Shared by the
/// services screen and the summary's "What are you sending?" chips.
final bookableServicesProvider = FutureProvider<List<ServiceModel>>((
  ref,
) async {
  final repo = ref.watch(servicesRepositoryProvider);
  final result = await repo.getServices();
  List<ServiceModel> services;
  if (result.success && result.data != null && result.data!.isNotEmpty) {
    services = result.data!;
  } else {
    services = kFallbackServices;
  }
  ref.read(createOrderFlowProvider.notifier).validateCachedServices(services);
  return services;
});

// ─── Service grid card — animated version ────────────────────────────────────

class _ServiceGridCard extends StatefulWidget {
  final ServiceModel service;
  final bool isSelected;
  final VoidCallback onTap;

  const _ServiceGridCard({
    required this.service,
    required this.isSelected,
    required this.onTap,
  });

  @override
  State<_ServiceGridCard> createState() => _ServiceGridCardState();
}

class _ServiceGridCardState extends State<_ServiceGridCard>
    with TickerProviderStateMixin {
  late final AnimationController _entranceCtrl;
  late final AnimationController _floatCtrl;
  late final AnimationController _shimmerCtrl;
  late final Animation<double> _scaleAnim;
  late final Animation<Offset> _slideAnim;
  late final Animation<double> _floatAnim;

  double _tapScale = 1.0;

  @override
  void initState() {
    super.initState();

    // Staggered entrance — slide up + fade in
    _entranceCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 500),
    );
    _scaleAnim = CurvedAnimation(
      parent: _entranceCtrl,
      curve: Curves.easeOutBack,
    );
    _slideAnim = Tween<Offset>(
      begin: const Offset(0, 0.3),
      end: Offset.zero,
    ).animate(
      CurvedAnimation(parent: _entranceCtrl, curve: Curves.easeOutCubic),
    );
    _entranceCtrl.forward();

    // Floating emoji — gentle hover
    _floatCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2000),
    )..repeat(reverse: true);
    _floatAnim = Tween<double>(
      begin: -3,
      end: 3,
    ).animate(CurvedAnimation(parent: _floatCtrl, curve: Curves.easeInOut));

    // Shimmer sweep
    _shimmerCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2500),
    )..repeat();
  }

  @override
  void dispose() {
    _entranceCtrl.dispose();
    _floatCtrl.dispose();
    _shimmerCtrl.dispose();
    super.dispose();
  }

  void _onTapDown(_) => setState(() => _tapScale = 0.93);
  void _onTapUp(_) {
    setState(() => _tapScale = 1.0);
    widget.onTap();
  }

  void _onTapCancel() => setState(() => _tapScale = 1.0);

  @override
  Widget build(BuildContext context) {
    return SlideTransition(
      position: _slideAnim,
      child: FadeTransition(
        opacity: _scaleAnim,
        child: AnimatedScale(
          scale: _tapScale,
          duration: const Duration(milliseconds: 120),
          curve: Curves.easeOut,
          child: GestureDetector(
            onTapDown: _onTapDown,
            onTapUp: _onTapUp,
            onTapCancel: _onTapCancel,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 250),
              curve: Curves.easeOut,
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 10),
              decoration: BoxDecoration(
                color:
                    widget.isSelected
                        ? context.colors.primary.withOpacity(0.06)
                        : context.colors.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color:
                      widget.isSelected
                          ? AppColors.brandBlue
                          : context.colors.cardBorder,
                  width: widget.isSelected ? 1.8 : 0.5,
                ),
                boxShadow:
                    widget.isSelected
                        ? [
                          BoxShadow(
                            color: context.colors.primary.withOpacity(0.15),
                            blurRadius: 12,
                            offset: const Offset(0, 4),
                          ),
                        ]
                        : [
                          BoxShadow(
                            color: Colors.black.withOpacity(0.04),
                            blurRadius: 6,
                            offset: const Offset(0, 2),
                          ),
                        ],
              ),
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  // Check indicator with scale animation
                  if (widget.isSelected)
                    Positioned(
                      top: 0,
                      right: 0,
                      child: TweenAnimationBuilder<double>(
                        tween: Tween(begin: 0, end: 1),
                        duration: const Duration(milliseconds: 300),
                        curve: Curves.elasticOut,
                        builder:
                            (_, v, child) =>
                                Transform.scale(scale: v, child: child),
                        child: Container(
                          width: 20,
                          height: 20,
                          decoration: BoxDecoration(
                            color: context.colors.brandBlue,
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.check_rounded,
                            size: 13,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),

                  // Content
                  Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Floating emoji
                        AnimatedBuilder(
                          animation: _floatAnim,
                          builder:
                              (_, child) => Transform.translate(
                                offset: Offset(0, _floatAnim.value),
                                child: child,
                              ),
                          child: Container(
                            width: 46,
                            height: 46,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: context.colors.primary.withValues(
                                alpha: .10,
                              ),
                            ),
                            child: Icon(
                              serviceIcon(widget.service.name),
                              color: context.colors.primary,
                              size: 24,
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          widget.service.name,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color:
                                widget.isSelected
                                    ? AppColors.brandBlue
                                    : context.colors.textPrimary,
                            height: 1.2,
                          ),
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 3),
                        Text(
                          'from \u{20B9}${widget.service.pricePerPiece.toStringAsFixed(0)}/${_unitShort(widget.service)}',
                          style: TextStyle(
                            fontSize: 11,
                            color:
                                widget.isSelected
                                    ? context.colors.primaryLight
                                    : context.colors.primary,
                            fontWeight: FontWeight.w600,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  String _unitShort(ServiceModel s) {
    final n = s.name.toLowerCase();
    if (n.contains('shoe')) return 'pr';
    if (n.contains('bed') || n.contains('pillow')) return 'set';
    if (n.contains('curtain')) return 'panel';
    return 'pc';
  }
}

// ─── Bottom bar ─────────────────────────────────────────────────────────────

class _BottomBar extends StatefulWidget {
  final int selectedCount;
  final VoidCallback? onBookPickup;
  final VoidCallback? onAddItems;
  final bool itemsOnly;

  const _BottomBar({
    this.itemsOnly = false,
    required this.selectedCount,
    required this.onBookPickup,
    required this.onAddItems,
  });

  @override
  State<_BottomBar> createState() => _BottomBarState();
}

class _BottomBarState extends State<_BottomBar>
    with SingleTickerProviderStateMixin {
  // null = nothing chosen (no default — a conscious choice is required);
  // true = "Add items & see price", false = "Rider counts at pickup".
  // Defaults to "Rider counts" — the quickest path, and the same one the home
  // quick-book card uses. Customers who want a price upfront switch to items.
  late bool? _pricingChoice = widget.itemsOnly ? true : false;
  // Set when Continue is tapped without a choice — drives the soft nudge.
  bool _showNudge = false;
  late final AnimationController _shake;

  @override
  void initState() {
    super.initState();
    _shake = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 500),
    );
  }

  @override
  void dispose() {
    _shake.dispose();
    super.dispose();
  }

  void _onContinue() {
    if (widget.itemsOnly) {
      widget.onAddItems?.call();
      return;
    }
    if (_pricingChoice == null) {
      // Soft guard — re-surface the intimation instead of proceeding.
      setState(() => _showNudge = true);
      _shake.forward(from: 0);
      return;
    }
    (_pricingChoice == true ? widget.onAddItems : widget.onBookPickup)?.call();
  }

  @override
  Widget build(BuildContext context) {
    // Only "Add items now" needs services (it asks how many of each). Rider
    // counts works with none; with no choice, tapping nudges instead.
    final enabled = _pricingChoice != true || widget.onAddItems != null;
    final c = context.colors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        // Recede the bar (use the page background) so the pricing cards, which
        // sit on the lighter `surface`/`surfaceLight`, clearly stand on top of
        // it — the previous surface-on-surface had no contrast in dark mode.
        color: isDark ? c.background : c.surface,
        border: Border(top: BorderSide(color: c.border, width: 0.5)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!widget.itemsOnly) ...[
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'HOW SHOULD WE PRICE IT?',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.8,
                    color: c.textSecondary,
                  ),
                ),
              ),
              const SizedBox(height: 6),

              // Soft nudge — the same friendly intimation, re-surfaced when the
              // user tries to Continue without choosing. Dismissible.
              AnimatedSize(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOut,
                child:
                    _showNudge
                        ? _NudgeBanner(
                          onDismiss: () => setState(() => _showNudge = false),
                        )
                        : const SizedBox(width: double.infinity),
              ),

              // The two self-explaining cards (no default selection).
              PricingChoiceCards(
                selected: _pricingChoice,
                highlight: _showNudge,
                onSelect:
                    (v) => setState(() {
                      _pricingChoice = v;
                      _showNudge = false;
                    }),
                onCompare: () => showPricingCompareSheet(context),
              ),

              const SizedBox(height: 8),
              Divider(height: 1, thickness: 0.6, color: c.border),
              const SizedBox(height: 8),
            ],
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        widget.selectedCount == 0 && _pricingChoice == false
                            ? 'Services optional'
                            : '${widget.selectedCount} service${widget.selectedCount == 1 ? '' : 's'}',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: c.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        widget.itemsOnly
                            ? (widget.selectedCount == 0
                                ? 'Pick what you’re sending'
                                : 'Next: add how many of each')
                            : _pricingChoice == null
                            ? 'Choose how to price your order'
                            : _pricingChoice == true
                            ? (widget.selectedCount == 0
                                ? 'Pick at least one service'
                                : 'You’ll see the exact price next')
                            : 'Rider will count everything at pickup',
                        style: TextStyle(
                          fontSize: 11,
                          color:
                              (_pricingChoice == null && !widget.itemsOnly)
                                  ? c.textHint
                                  : c.primary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                // Continue — shakes and re-shows the nudge when no choice.
                AnimatedBuilder(
                  animation: _shake,
                  builder: (context, child) {
                    final dx =
                        math.sin(_shake.value * math.pi * 6) *
                        6 *
                        (1 - _shake.value);
                    return Transform.translate(
                      offset: Offset(dx, 0),
                      child: child,
                    );
                  },
                  child: GestureDetector(
                    onTap: enabled ? _onContinue : null,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        gradient:
                            enabled
                                ? const LinearGradient(
                                  colors: [
                                    AppColors.brandBlue,
                                    AppColors.brandBlueDark,
                                  ],
                                )
                                : null,
                        color: enabled ? null : c.textHint,
                        borderRadius: BorderRadius.circular(12),
                        boxShadow:
                            enabled
                                ? [
                                  BoxShadow(
                                    color: c.primary.withValues(alpha: 0.25),
                                    blurRadius: 14,
                                    offset: const Offset(0, 4),
                                  ),
                                ]
                                : null,
                      ),
                      child: Text(
                        widget.itemsOnly
                            ? 'Add items \u{2192}'
                            : 'Continue \u{2192}',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color:
                              enabled
                                  ? Colors.white
                                  : Colors.white.withValues(alpha: 0.7),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ─── Soft nudge banner (points at the cards) ────────────────────────────────

class _NudgeBanner extends StatelessWidget {
  final VoidCallback onDismiss;
  const _NudgeBanner({required this.onDismiss});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 9, 10, 9),
      decoration: BoxDecoration(
        color: Color.alphaBlend(
          AppColors.gold.withValues(alpha: 0.14),
          c.surface,
        ),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.gold),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('\u{1F447}', style: TextStyle(fontSize: 18)), // 👇
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'One quick choice',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: c.textPrimary,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  'Pick how you’d like to price this order — tap a card. Both cost the same!',
                  style: TextStyle(
                    fontSize: 11,
                    color: c.textSecondary,
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          GestureDetector(
            onTap: onDismiss,
            behavior: HitTestBehavior.opaque,
            child: Padding(
              padding: const EdgeInsets.all(2),
              child: Icon(Icons.close_rounded, size: 16, color: c.textHint),
            ),
          ),
        ],
      ),
    );
  }
}

// ─── Shimmer ─────────────────────────────────────────────────────────────────

class _ServicesShimmer extends StatelessWidget {
  const _ServicesShimmer();

  @override
  Widget build(BuildContext context) {
    return ShimmerLoader(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: GridView.builder(
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            crossAxisSpacing: 8,
            mainAxisSpacing: 8,
            childAspectRatio: 1.2,
          ),
          itemCount: 6,
          itemBuilder:
              (_, __) => Container(
                decoration: BoxDecoration(
                  color: context.colors.surfaceLight,
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
        ),
      ),
    );
  }
}
