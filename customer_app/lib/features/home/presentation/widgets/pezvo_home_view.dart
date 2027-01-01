import 'package:flutter/material.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/theme/app_color_scheme.dart';
import '../../../../core/widgets/gold.dart';
import '../../../../core/services/analytics.dart';
import '../../domain/models/home_data_model.dart';

/// Shared by the connected app and the offline design preview.
/// All account data and actions are supplied by the parent; no sample customer
/// data or network calls live in this view.
class PezvoHomeView extends StatelessWidget {
  const PezvoHomeView({
    super.key,
    required this.name,
    required this.onBook,
    required this.onServices,
    required this.onOrders,
    required this.onAddress,
    required this.onSupport,
    required this.onCare,
    required this.onCart,
    required this.onRefresh,
    this.onTrack,
    this.onAssistant,
    this.activeOrder,
    this.orderLoading = false,
    this.orderError = false,
    this.draftItems = 0,
    this.hasDraft = false,
    this.careCount = 0,
    this.header,
    this.bookingCard,
    this.serviceTiles,
    this.offers,
    this.greeting,
    this.topCard,
    this.engagement,
    this.showIntro = true,
    this.showCare = true,
  });

  /// Adaptive home (connected app): a greeting for the customer's moment,
  /// a card above booking (live order, scratch card, win-back), reward tiles
  /// under the services, and whether the how-it-works steps and care card
  /// still earn their space.
  final String? greeting;
  final Widget? topCard, engagement;
  final bool showIntro, showCare;

  /// Optional connected-app sections (A+B home). When null the view falls back
  /// to the original layout, which the offline preview still uses.
  final Widget? header, bookingCard, serviceTiles, offers;

  final String name;
  final VoidCallback onBook, onServices, onOrders, onAddress, onSupport;
  final VoidCallback onCare, onCart;
  final VoidCallback? onTrack, onAssistant;
  final Future<void> Function() onRefresh;
  final ActiveOrderSummary? activeOrder;
  final bool orderLoading, orderError, hasDraft;
  final int draftItems, careCount;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Scaffold(
      backgroundColor: c.background,
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: onRefresh,
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: Padding(
                  // Offer strip sits close under the status bar.
                  padding: EdgeInsets.fromLTRB(
                    20,
                    header != null ? 4 : 16,
                    20,
                    28,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (header != null)
                        header!
                      else ...[
                        Row(
                          children: [
                            Image.asset(
                              'assets/logo/pezvo_icon.png',
                              width: 44,
                              height: 44,
                              excludeFromSemantics: true,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'PEZVO',
                                    style: TextStyle(
                                      fontSize: 21,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: 3,
                                      color: c.primary,
                                    ),
                                  ),
                                  Text(
                                    'Confidence in Every Fold.',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: c.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              onPressed: onSupport,
                              tooltip: 'Help and support',
                              icon: const Icon(Icons.support_agent_outlined),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        TextButton.icon(
                          onPressed: onAddress,
                          icon: const Icon(
                            Icons.location_on_outlined,
                            size: 20,
                          ),
                          label: const Text('Pickup addresses'),
                          style: TextButton.styleFrom(
                            alignment: Alignment.centerLeft,
                            foregroundColor: c.textSecondary,
                            minimumSize: const Size(48, 48),
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      HomeGreeting(
                        text:
                            greeting ??
                            (bookingCard != null
                                ? (name.isEmpty
                                    ? 'When should we come?'
                                    : 'Hi $name, when should we come?')
                                : name.isEmpty
                                ? 'A little care. More free time.'
                                : 'Hello, $name.'),
                        name: name,
                      ),
                      if (bookingCard == null) ...[
                        const SizedBox(height: 8),
                        Text(
                          'Your day is full. Leave the laundry to us.',
                          style: TextStyle(
                            fontSize: 15,
                            height: 1.5,
                            color: c.textSecondary,
                          ),
                        ),
                      ],
                      SizedBox(height: bookingCard == null ? 24 : 14),
                      if (orderLoading) ...[
                        const LinearProgressIndicator(
                          semanticsLabel: 'Checking your active order',
                        ),
                        const SizedBox(height: 16),
                      ],
                      if (orderError) ...[
                        _Surface(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('We couldn’t refresh your order.'),
                              TextButton(
                                onPressed: onOrders,
                                child: const Text('Open orders and retry'),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                      ],
                      if (activeOrder != null) ...[
                        _OrderCard(
                          order: activeOrder!,
                          onTap: onTrack ?? onOrders,
                        ),
                        const SizedBox(height: 16),
                      ],
                      if (hasDraft) ...[
                        _ContinueBookingCard(
                          detail:
                              draftItems > 0
                                  ? '$draftItems item${draftItems == 1 ? '' : 's'} in your bag'
                                  : 'Your selected services are saved',
                          onTap: onCart,
                        ),
                        const SizedBox(height: 16),
                      ],
                      if (topCard != null) ...[
                        topCard!,
                        const SizedBox(height: 14),
                      ],
                      if (bookingCard != null)
                        bookingCard!
                      else
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(24),
                          decoration: BoxDecoration(
                            color: AppColors.primary,
                            borderRadius: BorderRadius.circular(28),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  const Icon(
                                    Icons.auto_awesome_outlined,
                                    color: AppColors.gold,
                                    size: 20,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'LAUNDRY, SIMPLIFIED',
                                      style: TextStyle(
                                        color: Colors.white.withValues(
                                          alpha: .85,
                                        ),
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: 1.6,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 22),
                              const Text(
                                'Fresh clothes.\nOne less chore.',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 34,
                                  height: 1.08,
                                  letterSpacing: -1.2,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 14),
                              const Text(
                                'Pick a time. We’ll count and confirm your items at pickup.',
                                style: TextStyle(
                                  color: Color(0xFFD4EAED),
                                  fontSize: 15,
                                  height: 1.5,
                                ),
                              ),
                              const SizedBox(height: 24),
                              FilledButton.icon(
                                onPressed: onBook,
                                icon: const Icon(Icons.arrow_forward_rounded),
                                iconAlignment: IconAlignment.end,
                                label: const Text('Schedule a pickup'),
                                style: FilledButton.styleFrom(
                                  backgroundColor: Colors.white,
                                  foregroundColor: AppColors.primary,
                                  minimumSize: const Size(double.infinity, 56),
                                  textStyle: const TextStyle(
                                    fontFamily: 'Rubik',
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 12),
                              const Text(
                                'No item counting needed to book. Final price after inspection.',
                                style: TextStyle(
                                  color: Color(0xFFD4EAED),
                                  fontSize: 12,
                                  height: 1.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                      if (serviceTiles != null) ...[
                        const SizedBox(height: 18),
                        serviceTiles!,
                        if (engagement != null) ...[
                          const SizedBox(height: 12),
                          engagement!,
                        ],
                        if (offers != null) ...[
                          const SizedBox(height: 16),
                          offers!,
                        ],
                      ] else ...[
                        const SizedBox(height: 24),
                        _SectionHeading(
                          title: 'Care for every day',
                          action: 'View prices',
                          onTap: onServices,
                        ),
                        const SizedBox(height: 8),
                        LayoutBuilder(
                          builder: (context, constraints) {
                            final single =
                                constraints.maxWidth < 280 ||
                                MediaQuery.textScalerOf(context).scale(14) > 22;
                            final width =
                                single
                                    ? constraints.maxWidth
                                    : (constraints.maxWidth - 12) / 2;
                            return Wrap(
                              spacing: 12,
                              runSpacing: 12,
                              children: [
                                _ServiceTile(
                                  width: width,
                                  icon: Icons.local_laundry_service_outlined,
                                  title: 'Laundry',
                                  detail: 'Everyday essentials',
                                  onTap: onServices,
                                ),
                                _ServiceTile(
                                  width: width,
                                  icon: Icons.checkroom_outlined,
                                  title: 'Dry cleaning',
                                  detail: 'Your special pieces',
                                  onTap: onServices,
                                ),
                                _ServiceTile(
                                  width: width,
                                  icon: Icons.iron_outlined,
                                  title: 'Steam ironing',
                                  detail: 'Ready for your day',
                                  onTap: onServices,
                                ),
                                _ServiceTile(
                                  width: width,
                                  icon: Icons.cleaning_services_outlined,
                                  title: 'Special care',
                                  detail: 'Explore the catalogue',
                                  onTap: onServices,
                                ),
                              ],
                            );
                          },
                        ),
                      ],
                      if (showCare) ...[
                        const SizedBox(height: 24),
                        _ActionTile(
                          icon: Icons.tune_rounded,
                          title: 'Your care preferences',
                          detail:
                              careCount > 0
                                  ? '$careCount saved requests · change anytime'
                                  : 'Delicates, stains, and finishing touches',
                          onTap: onCare,
                        ),
                      ],
                      if (showIntro) ...[
                        const SizedBox(height: 24),
                        Text(
                          'From your door. Back with care.',
                          style: TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w700,
                            color: c.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 16),
                        const _Step(
                          number: '01',
                          title: 'Choose your pickup',
                          detail:
                              'Select a time and address that work for you.',
                        ),
                        const _Step(
                          number: '02',
                          title: 'Confirm the details',
                          detail:
                              'Review the item count and price with our rider.',
                        ),
                        const _Step(
                          number: '03',
                          title: 'Follow your order',
                          detail: 'See updates from pickup to delivery.',
                        ),
                      ],
                      if (onAssistant != null) ...[
                        const SizedBox(height: 16),
                        _ActionTile(
                          icon: Icons.chat_bubble_outline_rounded,
                          title: 'Prefer a little guidance?',
                          detail: 'Open the booking assistant',
                          onTap: onAssistant!,
                        ),
                      ],
                      const SizedBox(height: 24),
                      Center(
                        child: Text(
                          'A little freshness goes a long way.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: c.textSecondary,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Surface extends StatelessWidget {
  const _Surface({required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      color: context.colors.surface,
      border: Border.all(color: context.colors.cardBorder),
      borderRadius: BorderRadius.circular(20),
    ),
    child: child,
  );
}

class _OrderCard extends StatelessWidget {
  const _OrderCard({required this.order, required this.onTap});
  final ActiveOrderSummary order;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => _Surface(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.local_shipping_outlined, color: context.colors.primary),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'YOUR ACTIVE ORDER',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1,
                  color: context.colors.textSecondary,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          order.statusLabel,
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w700,
            color: context.colors.textPrimary,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          order.orderNumber,
          style: TextStyle(color: context.colors.textSecondary),
        ),
        if (order.estimatedDelivery?.isNotEmpty == true) ...[
          const SizedBox(height: 6),
          Text('Estimated delivery: ${order.estimatedDelivery}'),
        ],
        const SizedBox(height: 12),
        LinearProgressIndicator(
          value: (order.currentStep.clamp(0, 3) + 1) / 4,
          minHeight: 5,
          borderRadius: BorderRadius.circular(4),
          semanticsLabel: 'Order progress: ${order.statusLabel}',
        ),
        const SizedBox(height: 8),
        TextButton.icon(
          onPressed: onTap,
          label: const Text('Track order'),
          icon: const Icon(Icons.arrow_forward_rounded),
          iconAlignment: IconAlignment.end,
          style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
        ),
      ],
    ),
  );
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading({
    required this.title,
    required this.action,
    required this.onTap,
  });
  final String title, action;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.spaceBetween,
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: 12,
    children: [
      Text(
        title,
        style: TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.w700,
          color: context.colors.textPrimary,
        ),
      ),
      TextButton(
        onPressed: onTap,
        style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
        child: Text(action),
      ),
    ],
  );
}

class _ServiceTile extends StatelessWidget {
  const _ServiceTile({
    required this.width,
    required this.icon,
    required this.title,
    required this.detail,
    required this.onTap,
  });
  final double width;
  final IconData icon;
  final String title, detail;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    child: Material(
      color: context.colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: context.colors.cardBorder),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: context.colors.primary, size: 30),
              const SizedBox(height: 18),
              Text(
                title,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: context.colors.textPrimary,
                ),
              ),
              const SizedBox(height: 5),
              Text(
                detail,
                style: TextStyle(
                  fontSize: 12,
                  height: 1.4,
                  color: context.colors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Saved booking: the app's teal premium card with a gold edge, like the
/// "Same as last time?" card, so an unfinished bag stands out.
class _ContinueBookingCard extends StatelessWidget {
  const _ContinueBookingCard({required this.detail, required this.onTap});
  final String detail;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => PremiumCard(
    onTap: () {
      Analytics().track('continue_booking_tapped');
      onTap();
    },
    radius: 20,
    padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
    semanticLabel: 'Continue your booking, $detail',
    child: Row(
      children: [
        Container(
          width: 46,
          height: 46,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.white.withValues(alpha: .12),
            border: Border.all(color: GoldTones.gold.withValues(alpha: .7)),
          ),
          child: const Icon(
            Icons.shopping_bag_outlined,
            color: GoldTones.light,
            size: 22,
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Continue your booking',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                detail,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: GoldTones.light,
                ),
              ),
            ],
          ),
        ),
        const Icon(Icons.chevron_right_rounded, color: premiumSoft),
      ],
    ),
  );
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({
    required this.icon,
    required this.title,
    required this.detail,
    required this.onTap,
  });
  final IconData icon;
  final String title, detail;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Material(
    color: context.colors.surface,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(20),
      side: BorderSide(color: context.colors.cardBorder),
    ),
    clipBehavior: Clip.antiAlias,
    child: ListTile(
      onTap: onTap,
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
      leading: Icon(icon, color: context.colors.primary),
      title: Text(
        title,
        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
      ),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 5),
        child: Text(detail, style: const TextStyle(fontSize: 13, height: 1.4)),
      ),
      trailing: const Icon(Icons.chevron_right_rounded),
    ),
  );
}

class _Step extends StatelessWidget {
  const _Step({
    required this.number,
    required this.title,
    required this.detail,
  });
  final String number, title, detail;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 18),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 36,
          height: 36,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: context.colors.surfaceLight,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            number,
            style: TextStyle(
              color: context.colors.primary,
              fontWeight: FontWeight.w700,
              fontSize: 12,
            ),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: context.colors.textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                detail,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.5,
                  color: context.colors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

/// Home greeting: compact, with the customer's first name in gold and a
/// shimmer that sweeps across it a few times on arrival (none when the system
/// asks for reduced motion). The sentence stays one text for screen readers.
class HomeGreeting extends StatefulWidget {
  const HomeGreeting({super.key, required this.text, required this.name});

  final String text;
  final String name;

  @override
  State<HomeGreeting> createState() => _HomeGreetingState();
}

class _HomeGreetingState extends State<HomeGreeting>
    with SingleTickerProviderStateMixin {
  late final AnimationController _shine;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    _shine = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started || MediaQuery.of(context).disableAnimations) return;
    _started = true;
    _sweep(3);
  }

  Future<void> _sweep(int times) async {
    for (var i = 0; i < times && mounted; i++) {
      try {
        await _shine.forward(from: 0).orCancel;
      } on TickerCanceled {
        return;
      }
    }
  }

  @override
  void dispose() {
    _shine.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final style = TextStyle(
      fontSize: 21,
      height: 1.2,
      letterSpacing: -.4,
      fontWeight: FontWeight.w700,
      color: c.textPrimary,
    );
    final name = widget.name;
    final at = name.isEmpty ? -1 : widget.text.indexOf(name);
    if (at < 0) return Text(widget.text, style: style);

    const gold = Color(0xFFE2B76A);
    final accent = c.accent;
    return LayoutBuilder(
      builder:
          (context, box) => AnimatedBuilder(
            animation: _shine,
            builder: (context, _) {
              final moving = _shine.isAnimating;
              // A gold band travels across the line; only the name uses it.
              final t = _shine.value * 1.6 - .3;
              final paint =
                  Paint()
                    ..shader = LinearGradient(
                      colors:
                          moving
                              ? [accent, gold, accent]
                              : [accent, accent, accent],
                      stops: [
                        (t - .12).clamp(0.0, 1.0),
                        t.clamp(0.0, 1.0),
                        (t + .12).clamp(0.0, 1.0),
                      ],
                    ).createShader(
                      Rect.fromLTWH(0, 0, box.maxWidth, style.fontSize! * 3),
                    );
              return Text.rich(
                TextSpan(
                  style: style,
                  children: [
                    TextSpan(text: widget.text.substring(0, at)),
                    TextSpan(
                      text: name,
                      style: style.copyWith(color: null, foreground: paint),
                    ),
                    TextSpan(text: widget.text.substring(at + name.length)),
                  ],
                ),
              );
            },
          ),
    );
  }
}
