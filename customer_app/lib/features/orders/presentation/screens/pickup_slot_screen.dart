import 'package:flutter/material.dart';
import 'package:pezvo_app/core/widgets/loading_overlay.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:pezvo_app/core/constants/app_colors.dart';
import 'package:pezvo_app/core/constants/app_text_styles.dart';

import 'package:pezvo_app/features/orders/domain/models/slot_model.dart';
import 'package:pezvo_app/features/orders/presentation/providers/create_order_provider.dart';
import 'package:pezvo_app/features/orders/presentation/providers/order_provider.dart';
import 'package:pezvo_app/core/providers/app_config_provider.dart';
import 'package:pezvo_app/core/theme/app_color_scheme.dart';
import 'package:pezvo_app/core/widgets/gold.dart';

class PickupSlotScreen extends ConsumerStatefulWidget {
  const PickupSlotScreen({super.key});

  @override
  ConsumerState<PickupSlotScreen> createState() => _PickupSlotScreenState();
}

class _PickupSlotScreenState extends ConsumerState<PickupSlotScreen> {
  late DateTime _selectedDate;
  late List<DateTime> _dates;
  bool _hasAutoAdvanced = false;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    // Generate next 7 days
    _dates = List.generate(7, (i) {
      final d = now.add(Duration(days: i));
      return DateTime(d.year, d.month, d.day);
    });

    // If it's past the last pickup slot window (8 PM), skip today entirely
    // — just like DMart / Zepto / BigBasket do.
    if (now.hour >= 20) {
      _selectedDate = _dates.length > 1 ? _dates[1] : today;
      _hasAutoAdvanced = true;
    } else {
      _selectedDate = today;
    }
  }

  String _formatDate(DateTime d) => DateFormat('yyyy-MM-dd').format(d);

  /// When slots load and every one is expired/full, auto-advance to the
  /// next date that might have availability (runs only once).
  void _autoAdvanceIfAllExpired(List<SlotModel> slots) {
    if (_hasAutoAdvanced) return;
    final allUnavailable =
        slots.isNotEmpty && slots.every((s) => !s.isSelectable);
    if (!allUnavailable) return;

    // Find the next date in the list after _selectedDate
    final idx = _dates.indexOf(_selectedDate);
    if (idx >= 0 && idx < _dates.length - 1) {
      _hasAutoAdvanced = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _selectedDate = _dates[idx + 1]);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final dateStr = _formatDate(_selectedDate);
    final slotsAsync = ref.watch(slotsProvider(dateStr));
    final flowState = ref.watch(createOrderFlowProvider);
    final notifier = ref.read(createOrderFlowProvider.notifier);
    final selectedSlot = flowState.selectedSlot;
    final selectedAddress = flowState.selectedAddress;
    final isExpress = flowState.isExpressDelivery;
    final isUrgent = flowState.isUrgent;

    final now = DateTime.now();

    // Urgent / ASAP pickup — only offered when enabled AND within operating
    // hours (so we never promise an immediate pickup no one can dispatch).
    final config = ref.watch(appConfigProvider);
    final withinHours =
        now.hour >= config.urgentHoursOpen &&
        now.hour < config.urgentHoursClose;
    final showAsap = config.urgentPickupEnabled && withinHours;
    // A booking can proceed with a scheduled slot OR the urgent choice.
    final canContinue = selectedSlot != null || isUrgent;

    // Auto-advance past today if all slots are gone
    slotsAsync.whenData(_autoAdvanceIfAllExpired);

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
        title: Text(
          'Pickup Slot',
          style: AppTextStyles.heading3.copyWith(
            color: context.colors.textPrimary,
          ),
        ),
        titleSpacing: 0,
      ),
      body: Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // ── AS SOON AS POSSIBLE (urgent / ASAP) ──
                  if (showAsap)
                    _AsapCard(
                      selected: isUrgent,
                      fee: config.urgentPickupFee,
                      onTap: () => notifier.setUrgent(!isUrgent),
                    ),
                  if (showAsap)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 2),
                      child: Text(
                        'OR SCHEDULE A SLOT',
                        style: TextStyle(
                          color: context.colors.textHint,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.6,
                        ),
                      ),
                    ),

                  // ── SELECT DATE (matching mockup sec-title) ──
                  Padding(
                    padding: EdgeInsets.fromLTRB(16, 14, 16, 8),
                    child: Text(
                      'SELECT DATE',
                      style: TextStyle(
                        color: context.colors.textHint,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.6,
                      ),
                    ),
                  ),

                  // Date selector (horizontal scroll matching mockup)
                  SizedBox(
                    height: 68,
                    child: ListView.builder(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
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
                                // User made a manual choice — don't override it
                                _hasAutoAdvanced = true;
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
                                      ? context.colors.primary.withOpacity(0.05)
                                      : context.colors.surface,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color:
                                    isSelected
                                        ? AppColors.brandBlue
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
                                            ? AppColors.brandBlue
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
                                            ? AppColors.brandBlue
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

                  const SizedBox(height: 12),

                  // ── SELECT TIME (matching mockup sec-title) ──
                  Padding(
                    padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: Text(
                      'SELECT TIME',
                      style: TextStyle(
                        color: context.colors.textHint,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.6,
                      ),
                    ),
                  ),

                  // Time slots — 2-column grid (matching mockup)
                  slotsAsync.when(
                    loading:
                        () => const Padding(
                          padding: EdgeInsets.all(40),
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
                          padding: const EdgeInsets.all(40),
                          child: Center(
                            child: Column(
                              children: [
                                Icon(
                                  Icons.event_busy_rounded,
                                  color: context.colors.textSecondary,
                                  size: 48,
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  'No slots available',
                                  style: AppTextStyles.body.copyWith(
                                    color: context.colors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      }
                      return Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children:
                              slots.map((slot) {
                                final isSelected = selectedSlot?.id == slot.id;
                                return SizedBox(
                                  width:
                                      (MediaQuery.of(context).size.width -
                                          14 * 2 -
                                          8) /
                                      2,
                                  child: _SlotCard(
                                    slot: slot,
                                    isSelected: isSelected,
                                    onTap:
                                        slot.isSelectable
                                            ? () => notifier.setSlot(slot)
                                            : null,
                                  ),
                                );
                              }).toList(),
                        ),
                      );
                    },
                  ),

                  const SizedBox(height: 16),

                  // ── DELIVERY ADDRESS (matching mockup) ──
                  Padding(
                    padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: Text(
                      'DELIVERY ADDRESS',
                      style: TextStyle(
                        color: context.colors.textHint,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.6,
                      ),
                    ),
                  ),

                  GestureDetector(
                    onTap: () => context.push('/order/address'),
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 14),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: context.colors.surface,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: context.colors.cardBorder,
                          width: 0.5,
                        ),
                      ),
                      child:
                          selectedAddress != null
                              ? Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    selectedAddress.type == 'work'
                                        ? '\u{1F3E2}'
                                        : '\u{1F3E0}',
                                    style: const TextStyle(fontSize: 18),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          selectedAddress.label.isNotEmpty
                                              ? selectedAddress.label
                                              : selectedAddress.type == 'work'
                                              ? 'Work'
                                              : 'Home',
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                            color: context.colors.textPrimary,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          selectedAddress.fullAddress,
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: context.colors.textSecondary,
                                            height: 1.4,
                                          ),
                                          maxLines: 3,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ],
                                    ),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: AppColors.green.withOpacity(0.1),
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                    child: const Text(
                                      '\u{2713} Serviceable',
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w600,
                                        color: AppColors.green,
                                      ),
                                    ),
                                  ),
                                ],
                              )
                              : Row(
                                children: [
                                  const Text(
                                    '\u{1F4CD}',
                                    style: TextStyle(fontSize: 18),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'Select delivery address',
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w500,
                                        color: context.colors.textSecondary,
                                      ),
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

                  const SizedBox(height: 16),

                  // ── EXPRESS DELIVERY (matching mockup) ──
                  // Hidden when every line has a care level: Premium Express
                  // already includes the speed in its price.
                  if (!flowState.allCareLines) ...[
                    Padding(
                      padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
                      child: Text(
                        'EXPRESS DELIVERY',
                        style: TextStyle(
                          color: context.colors.textHint,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.6,
                        ),
                      ),
                    ),

                    GestureDetector(
                      onTap: () => notifier.setExpressDelivery(!isExpress),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        margin: const EdgeInsets.symmetric(horizontal: 14),
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color:
                              isExpress
                                  ? AppColors.amber.withOpacity(0.05)
                                  : context.colors.surface,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color:
                                isExpress
                                    ? AppColors.amber
                                    : context.colors.cardBorder,
                            width: isExpress ? 1.5 : 0.5,
                          ),
                        ),
                        child: Row(
                          children: [
                            const Text(
                              '\u{26A1}',
                              style: TextStyle(fontSize: 20),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${config.deliveryHoursExpress}-hr Express',
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: context.colors.textPrimary,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'Get clothes back in ${config.deliveryHoursExpress} hours',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: context.colors.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Text(
                              config.expressPriceLabel,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color:
                                    config.expressChargePercent > 0
                                        ? context.colors.textPrimary
                                        : AppColors.green,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],

                  const SizedBox(height: 80),
                ],
              ),
            ),
          ),

          // ── Bottom button (matching mockup: "Review Order →") ──
          Container(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            decoration: BoxDecoration(
              color: context.colors.surface,
              border: Border(
                top: BorderSide(color: context.colors.border, width: 0.5),
              ),
            ),
            child: SafeArea(
              top: false,
              child: GestureDetector(
                onTap:
                    canContinue ? () => context.push('/order/address') : null,
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  decoration: BoxDecoration(
                    gradient:
                        canContinue
                            ? LinearGradient(
                              colors: [
                                AppColors.brandBlue,
                                AppColors.brandBlueDark,
                              ],
                            )
                            : null,
                    color: canContinue ? null : context.colors.textHint,
                    borderRadius: BorderRadius.circular(12),
                    boxShadow:
                        canContinue
                            ? [
                              BoxShadow(
                                color: context.colors.primary.withOpacity(0.25),
                                blurRadius: 14,
                                offset: const Offset(0, 4),
                              ),
                            ]
                            : null,
                  ),
                  child: Text(
                    isUrgent
                        ? 'Review Order \u{2192}'
                        : 'Review Order \u{2192}',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color:
                          canContinue
                              ? Colors.white
                              : Colors.white.withOpacity(0.7),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ─── ASAP / urgent pickup card ───────────────────────────────────────────────

class _AsapCard extends StatelessWidget {
  final bool selected;
  final double fee;
  final VoidCallback onTap;
  const _AsapCard({
    required this.selected,
    required this.fee,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final accent = context.colors.accent;
    final feeText = fee > 0 ? '+\u{20B9}${fee.toStringAsFixed(0)}' : 'FREE';
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 2),
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: selected ? accent.withOpacity(0.12) : context.colors.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected ? accent : context.colors.border,
              width: selected ? 1.6 : 1,
            ),
            boxShadow:
                selected
                    ? [
                      BoxShadow(
                        color: accent.withOpacity(0.22),
                        blurRadius: 14,
                        offset: const Offset(0, 4),
                      ),
                    ]
                    : null,
          ),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: accent,
                  borderRadius: BorderRadius.circular(11),
                  boxShadow: [
                    BoxShadow(
                      color: accent.withOpacity(0.4),
                      blurRadius: 10,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                alignment: Alignment.center,
                child: const Icon(
                  Icons.bolt_rounded,
                  color: Colors.white,
                  size: 24,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          'As soon as possible',
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w800,
                            color: context.colors.textPrimary,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color:
                                fee > 0
                                    ? accent.withOpacity(0.15)
                                    : AppColors.green.withOpacity(0.15),
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: Text(
                            feeText,
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              color: fee > 0 ? accent : AppColors.green,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'Our team will call you to confirm the pickup time',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: context.colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              // Radio-style selected indicator.
              Container(
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: selected ? accent : Colors.transparent,
                  border: Border.all(
                    color: selected ? accent : context.colors.textHint,
                    width: 2,
                  ),
                ),
                child:
                    selected
                        ? const Icon(
                          Icons.check_rounded,
                          color: Colors.white,
                          size: 14,
                        )
                        : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ─── Slot card (matching mockup 2-column grid style) ─────────────────────────

class _SlotCard extends StatelessWidget {
  final SlotModel slot;
  final bool isSelected;
  final VoidCallback? onTap;

  const _SlotCard({
    required this.slot,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDisabled = slot.isExpired || slot.isFull;
    final gold = slot.isGoldenHour && slot.goldenHourRupees > 0 && !isDisabled;
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        decoration: BoxDecoration(
          // Expired/full slots keep the white card background so they remain
          // visually identifiable as slots — the line-through, hint text and
          // muted border carry the disabled state instead.
          color:
              isSelected
                  ? context.colors.primary.withOpacity(0.05)
                  : gold
                  ? AppColors.gold.withOpacity(0.10)
                  : context.colors.surface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color:
                isSelected
                    ? AppColors.brandBlue
                    : gold
                    ? AppColors.gold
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
              slot.shortLabel,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                color:
                    isDisabled
                        ? context.colors.textHint
                        : isSelected
                        ? AppColors.brandBlue
                        : context.colors.textPrimary,
                decoration: slot.isExpired ? TextDecoration.lineThrough : null,
                decorationColor: context.colors.textHint,
              ),
            ),
            const SizedBox(height: 4),
            if (gold)
              Text(
                '☀ Golden hour · +₹${slot.goldenHourRupees} bonus',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: GoldTones.text(context),
                ),
              )
            else
              _AvailabilityBadge(slot: slot),
          ],
        ),
      ),
    );
  }
}

class _AvailabilityBadge extends StatelessWidget {
  final SlotModel slot;
  const _AvailabilityBadge({required this.slot});

  @override
  Widget build(BuildContext context) {
    // Expired takes highest priority
    if (slot.isExpired) {
      return _badge(
        'Expired',
        context.colors.textHint,
        context.colors.textHint.withOpacity(0.12),
      );
    }
    if (slot.isFull) {
      return _badge('Full', AppColors.red, AppColors.red.withOpacity(0.15));
    }
    final remaining = slot.remainingCount;
    if (remaining == null) {
      return _badge(
        'Available',
        AppColors.green,
        AppColors.green.withOpacity(0.12),
      );
    }
    if (slot.isLow) {
      return _badge(
        '$remaining slot${remaining == 1 ? '' : 's'} left',
        AppColors.amber,
        AppColors.amber.withOpacity(0.12),
      );
    }
    return _badge(
      'Available',
      AppColors.green,
      AppColors.green.withOpacity(0.12),
    );
  }

  Widget _badge(String text, Color textColor, Color bgColor) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        text,
        style: AppTextStyles.caption.copyWith(
          color: textColor,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
