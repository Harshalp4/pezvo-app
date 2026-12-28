import 'package:flutter/material.dart';
import 'package:pezvo_app/core/providers/app_config_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:pezvo_app/core/constants/app_colors.dart';
import 'package:pezvo_app/core/constants/app_text_styles.dart';
import 'package:pezvo_app/core/widgets/celebration.dart';
import 'package:pezvo_app/core/widgets/gold.dart';
import 'package:pezvo_app/core/widgets/loading_overlay.dart';
import 'package:pezvo_app/core/widgets/pezvo_button.dart';
import 'package:pezvo_app/features/orders/domain/models/order_detail_model.dart';
import 'package:pezvo_app/features/orders/presentation/providers/order_provider.dart';
import 'package:pezvo_app/core/theme/app_color_scheme.dart';
import 'package:pezvo_app/features/services/presentation/widgets/care_level_picker.dart'
    show hoursLabel;

/// Booking-confirmed celebration: popper burst → keepable pickup ticket →
/// "what happens next" timeline → get-ready prep. A grateful, festive moment.
class OrderConfirmedScreen extends ConsumerStatefulWidget {
  final String orderId;

  const OrderConfirmedScreen({super.key, required this.orderId});

  @override
  ConsumerState<OrderConfirmedScreen> createState() =>
      _OrderConfirmedScreenState();
}

class _OrderConfirmedScreenState extends ConsumerState<OrderConfirmedScreen> {
  @override
  Widget build(BuildContext context) {
    final orderAsync = ref.watch(orderDetailProvider(widget.orderId));

    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: context.colors.background,
        body: orderAsync.when(
          loading:
              () => const Center(child: AppLoader(message: 'Just a moment…')),
          error: (e, _) => _content(context, null),
          data: (order) => _content(context, order),
        ),
        bottomNavigationBar: _BottomActions(orderId: widget.orderId),
      ),
    );
  }

  Widget _content(BuildContext context, dynamic order) {
    final c = context.colors;
    final orderNumber = order?.orderNumber ?? 'Booking received';
    final isAwaitingCount = order?.isAwaitingCount ?? false;
    final isUrgent = order?.isUrgent ?? false;
    final totalAmount = (order?.totalAmount ?? 0.0) as double;
    final walletUsed = ((order?.walletDiscount ?? 0.0) as num).toDouble();
    final goldenRupees = ((order?.goldenHourRupees ?? 0) as num).toInt();

    final config = ref.watch(appConfigProvider);
    // Care level booked (e.g. "Premium") and its promised turnaround.
    final careLevelName = (order?.careLevelName as String?)?.trim();
    final careHours = order?.careTurnaroundHours as int?;
    final hasCareLevel = careLevelName != null && careLevelName.isNotEmpty;
    final returnHours =
        order?.isExpressDelivery == true
            ? config.deliveryHoursExpress
            : (careHours ?? config.deliveryHoursStandard);
    final slot = order?.pickupSlot;
    final slotText =
        isUrgent
            ? 'Finding you the nearest rider…'
            : (slot != null ? '${slot.displayFull}' : 'Scheduled');

    // Delivery window chosen at booking (newer servers only).
    final deliveryText =
        order is OrderDetailModel ? order.deliveryDisplay : null;

    final address = order?.address;
    final addressLabel = (address?.label as String?) ?? 'Pickup address';
    final addressFull = (address?.fullAddress as String?) ?? '';

    // Distinct service names from the items (skip-count orders have none yet).
    final items = order?.items as List?;
    final services = <String>{};
    if (items != null) {
      for (final it in items) {
        final n = it.serviceName as String?;
        if (n != null && n.isNotEmpty) services.add(n);
      }
    }
    final servicesText =
        services.isNotEmpty ? services.join(' · ') : 'Your laundry';
    final servicesSub =
        isAwaitingCount
            ? 'Rider counts items at pickup'
            : 'Ready for expert care';
    // The level applies to ironing only, so it says so.
    final careTitle = hasCareLevel ? 'Ironing · $careLevelName' : null;
    final careSub =
        order?.isExpressDelivery == true
            ? 'Care level for ironing'
            : 'Ready in ${hoursLabel(returnHours)}';

    return Stack(
      children: [
        SafeArea(
          bottom: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 36),
                const Center(child: _SuccessCheck()),
                const SizedBox(height: 18),
                Text(
                  isUrgent
                      ? 'Urgent pickup requested! 🎉'
                      : 'Booking confirmed! 🎉',
                  textAlign: TextAlign.center,
                  style: AppTextStyles.heading1.copyWith(
                    fontSize: 23,
                    fontWeight: FontWeight.w800,
                    color: c.textPrimary,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  order == null ? 'Booking received' : '#$orderNumber',
                  textAlign: TextAlign.center,
                  style: AppTextStyles.caption.copyWith(color: c.textSecondary),
                ),
                const SizedBox(height: 10),
                Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.green.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(100),
                      border: Border.all(
                        color: AppColors.green.withValues(alpha: 0.4),
                      ),
                    ),
                    child: Text(
                      'Thank you — we’ll take great care of your laundry 💚',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.green,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 20),

                // ── Pickup ticket ──
                _Ticket(
                  title: isUrgent ? 'Urgent pickup' : 'Pickup booked',
                  badge: isAwaitingCount ? 'PAY AFTER' : 'COD',
                  rows: [
                    _TicketRowData(
                      '🛵',
                      slotText,
                      isUrgent
                          ? 'We’ll call to confirm the time'
                          : 'Rider arrives in this window to collect',
                    ),
                    if (addressFull.isNotEmpty)
                      _TicketRowData('🏠', addressLabel, addressFull),
                    _TicketRowData('🧺', servicesText, servicesSub),
                    if (careTitle != null)
                      _TicketRowData('✨', careTitle, careSub),
                    if (deliveryText != null)
                      _TicketRowData(
                        '🚚',
                        'Delivery $deliveryText',
                        'You can change this from your order',
                      ),
                  ],
                  payLabel:
                      isAwaitingCount
                          ? 'Pay after rider counts · est.'
                          : 'Amount',
                  payValue:
                      isAwaitingCount
                          ? '—'
                          : '₹${totalAmount.toStringAsFixed(0)}',
                ),
                const SizedBox(height: 22),

                // ── What happens next ──
                Text(
                  'What happens next',
                  style: AppTextStyles.heading3.copyWith(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 10),
                _TimelineCard(
                  isUrgent: isUrgent,
                  slotText: slotText,
                  returnHours: returnHours,
                ),
                const SizedBox(height: 22),

                // ── Get ready ──
                Text(
                  'Get ready for pickup',
                  style: AppTextStyles.heading3.copyWith(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 10),
                const _PrepCard(),

                // ── Pezvo Cash: used now, and what comes back after delivery ──
                if (_rewardLine(
                      walletUsed: walletUsed,
                      goldenRupees: goldenRupees,
                      cashbackPercent: config.cashbackPercent,
                    )
                    case final line?) ...[
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      vertical: 12,
                      horizontal: 12,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.gold.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: AppColors.gold.withValues(alpha: 0.5),
                        width: 0.8,
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const GoldCoin(size: 20),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            line,
                            textAlign: TextAlign.center,
                            style: AppTextStyles.body.copyWith(
                              color: GoldTones.text(context),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),

        // ── Popper celebration overlay ──
        const Positioned.fill(child: CelebrationBurst()),
      ],
    );
  }
}

/// "₹40 Pezvo Cash used. 1% cashback + ₹10 golden hour bonus come to your
/// Pezvo Cash after delivery." Null when there's nothing to say.
String? _rewardLine({
  required double walletUsed,
  required int goldenRupees,
  required double cashbackPercent,
}) {
  final parts = <String>[];
  if (walletUsed >= 1) {
    parts.add('₹${walletUsed.toStringAsFixed(0)} Pezvo Cash used.');
  }
  final back = <String>[
    if (cashbackPercent > 0)
      '${cashbackPercent == cashbackPercent.roundToDouble() ? cashbackPercent.toStringAsFixed(0) : cashbackPercent.toStringAsFixed(1)}% cashback',
    if (goldenRupees > 0) '₹$goldenRupees golden hour bonus',
  ];
  if (back.isNotEmpty) {
    parts.add(
      '${back.join(' + ')} ${back.length > 1 ? 'come' : 'comes'} to your Pezvo Cash after delivery.',
    );
  }
  return parts.isEmpty ? null : parts.join(' ');
}

// ─── Success check: pop-in + pulsing rings ──────────────────────────────────

class _SuccessCheck extends StatefulWidget {
  const _SuccessCheck();

  @override
  State<_SuccessCheck> createState() => _SuccessCheckState();
}

class _SuccessCheckState extends State<_SuccessCheck>
    with TickerProviderStateMixin {
  late final AnimationController _pop;
  late final AnimationController _ring;

  @override
  void initState() {
    super.initState();
    _pop = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    )..forward();
    _ring = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    )..repeat();
  }

  @override
  void dispose() {
    _pop.dispose();
    _ring.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 104,
      height: 104,
      child: AnimatedBuilder(
        animation: Listenable.merge([_pop, _ring]),
        builder: (context, _) {
          final pop = Curves.elasticOut.transform(_pop.value.clamp(0.0, 1.0));
          return Stack(
            alignment: Alignment.center,
            children: [
              for (final delay in [0.0, 0.5])
                _ringAt((_ring.value + delay) % 1.0),
              Transform.scale(
                scale: pop,
                child: Container(
                  width: 84,
                  height: 84,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [Color(0xFF35C07E), AppColors.green],
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Color(0x662E9E6B),
                        blurRadius: 22,
                        offset: Offset(0, 8),
                      ),
                    ],
                  ),
                  child: const Icon(
                    Icons.check_rounded,
                    color: Colors.white,
                    size: 46,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _ringAt(double t) {
    return Opacity(
      opacity: (1 - t) * 0.8,
      child: Container(
        width: 84 + t * 42,
        height: 84 + t * 42,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(
            color: const Color(0xFF35C07E).withValues(alpha: 0.9),
            width: 3,
          ),
        ),
      ),
    );
  }
}

// ─── Keepable pickup ticket ─────────────────────────────────────────────────

class _TicketRowData {
  final String emoji;
  final String title;
  final String sub;
  const _TicketRowData(this.emoji, this.title, this.sub);
}

class _Ticket extends StatelessWidget {
  final String title;
  final String badge;
  final List<_TicketRowData> rows;
  final String payLabel;
  final String payValue;

  const _Ticket({
    required this.title,
    required this.badge,
    required this.rows,
    required this.payLabel,
    required this.payValue,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: c.border, width: 0.5),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [AppColors.brandBlue, AppColors.brandBlueDark],
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(100),
                  ),
                  child: Text(
                    badge,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
          ),
          for (var i = 0; i < rows.length; i++)
            Container(
              decoration: BoxDecoration(
                border:
                    i == 0
                        ? null
                        : Border(
                          top: BorderSide(
                            color: c.border,
                            width: 1.2,
                            style: BorderStyle.solid,
                          ),
                        ),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 30,
                    height: 30,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: AppColors.brandBlue.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      rows[i].emoji,
                      style: const TextStyle(fontSize: 14),
                    ),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          rows[i].title,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: c.textPrimary,
                          ),
                        ),
                        Text(
                          rows[i].sub,
                          style: TextStyle(
                            fontSize: 11,
                            color: c.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          // Perforated pay row.
          DecoratedBox(
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: c.border, width: 2)),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    payLabel,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: c.textSecondary,
                    ),
                  ),
                  Text(
                    payValue,
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: c.textPrimary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ─── What-happens-next timeline ─────────────────────────────────────────────

class _TimelineCard extends StatelessWidget {
  final bool isUrgent;
  final String slotText;
  final int returnHours;

  const _TimelineCard({
    required this.isUrgent,
    required this.slotText,
    required this.returnHours,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final steps = <List<String>>[
      ['Booking confirmed', 'Just now · pay after pickup'],
      ['Rider assigned', 'Shortly — name & number will appear here'],
      ['Doorstep pickup', isUrgent ? 'We’ll call to confirm' : slotText],
      ['Expert cleaning', 'Washed, dry-cleaned & pressed with care'],
      [
        'Fresh back in about $returnHours hrs 🎉',
        'After pickup · folded, spotless, delivered',
      ],
    ];
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: c.border, width: 0.5),
      ),
      child: Column(
        children: [
          for (var i = 0; i < steps.length; i++)
            _TimelineItem(
              title: steps[i][0],
              sub: steps[i][1],
              active: i == 0,
              first: i == 0,
              last: i == steps.length - 1,
            ),
        ],
      ),
    );
  }
}

class _TimelineItem extends StatelessWidget {
  final String title;
  final String sub;
  final bool active;
  final bool first;
  final bool last;

  const _TimelineItem({
    required this.title,
    required this.sub,
    required this.active,
    required this.first,
    required this.last,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Column(
            children: [
              Container(
                width: 2.5,
                height: 8,
                color: first ? Colors.transparent : const Color(0xFFDDEBE2),
              ),
              Container(
                width: 13,
                height: 13,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: active ? AppColors.green : c.surface,
                  border: Border.all(
                    color:
                        active
                            ? const Color(0xFFBFE8CC)
                            : const Color(0xFFC9D9CE),
                    width: 3,
                  ),
                ),
              ),
              Expanded(
                child: Container(
                  width: 2.5,
                  color: last ? Colors.transparent : const Color(0xFFDDEBE2),
                ),
              ),
            ],
          ),
          const SizedBox(width: 12),
          // Expanded so long lines wrap instead of overflowing.
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: c.textPrimary,
                    ),
                  ),
                  Text(
                    sub,
                    style: TextStyle(fontSize: 10.5, color: c.textSecondary),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ─── Get-ready prep card ────────────────────────────────────────────────────

class _PrepCard extends StatelessWidget {
  const _PrepCard();

  static const _items = [
    ['🧺', 'Keep your items ready by the door'],
    ['👝', 'Separate delicates you want hand-washed'],
    ['📱', 'We’ll text the rider’s name & number soon'],
  ];

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: c.border, width: 0.5),
      ),
      child: Column(
        children: [
          for (var i = 0; i < _items.length; i++)
            Container(
              decoration: BoxDecoration(
                border:
                    i == 0
                        ? null
                        : Border(top: BorderSide(color: c.border, width: 1)),
              ),
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Row(
                children: [
                  Text(_items[i][0], style: const TextStyle(fontSize: 16)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _items[i][1],
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: c.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

// ─── Bottom actions ─────────────────────────────────────────────────────────

class _BottomActions extends StatelessWidget {
  final String orderId;
  const _BottomActions({required this.orderId});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(top: BorderSide(color: c.border, width: 0.5)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          child: Row(
            children: [
              Expanded(
                child: PezvoButton(
                  label: 'Go Home',
                  type: PezvoButtonType.outline,
                  onPressed: () => context.go('/home'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: PezvoButton(
                  label: 'Track Order',
                  icon: Icons.location_on_rounded,
                  onPressed: () => context.push('/order/$orderId/track'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
