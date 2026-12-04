import 'dart:math' as math;

import '../../../../core/widgets/pezvo_extras.dart';
import '../../../../core/providers/app_config_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/theme/app_color_scheme.dart';
import '../../../../core/widgets/gold.dart';
import '../../../orders/data/orders_repository.dart';
import '../../../rewards/data/engagement.dart';
import '../../../rewards/domain/models/rewards_models.dart';
import '../../../rewards/presentation/providers/rewards_provider.dart';

// ─── Which moment is the customer in? ───────────────────────────────────────

enum HomeMoment { newCustomer, inProgress, deliveredToday, regular, lapsed }

const _closed = {'delivered', 'cancelled'};

/// Decides what home leads with, from data the app already loads:
/// unrevealed scratch card → just delivered; open order → in progress;
/// no real orders → new; last order 21+ days ago → lapsed; else regular.
final homeMomentProvider = FutureProvider<HomeMoment>((ref) async {
  final page = await ref
      .watch(ordersRepositoryProvider)
      .getOrders(page: 1, pageSize: 10);
  final real =
      page.items.where((o) => o.status.toLowerCase() != 'cancelled').toList();
  if (real.isEmpty) return HomeMoment.newCustomer;

  List<ScratchCardModel> cards = const [];
  try {
    cards = await ref.watch(scratchCardsProvider.future);
  } catch (_) {}
  if (cards.any((c) => !c.isRevealed)) return HomeMoment.deliveredToday;

  if (real.any((o) => !_closed.contains(o.status.toLowerCase()))) {
    return HomeMoment.inProgress;
  }
  real.sort((a, b) => b.createdAt.compareTo(a.createdAt));
  final days = DateTime.now().difference(real.first.createdAt).inDays;
  return days >= 21 ? HomeMoment.lapsed : HomeMoment.regular;
});

String homeGreeting(HomeMoment? m, String name) {
  final n = name.isEmpty ? '' : ', $name';
  return switch (m) {
    HomeMoment.inProgress => 'Need another pickup$n?',
    HomeMoment.deliveredToday =>
      name.isEmpty ? 'Your clothes are back' : 'Your clothes are back, $name',
    HomeMoment.lapsed => 'Welcome back$n',
    _ =>
      name.isEmpty ? 'When should we come?' : 'Hi $name, when should we come?',
  };
}

// ─── Wallet pill (header) ────────────────────────────────────────────────────

class WalletPill extends ConsumerWidget {
  const WalletPill({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final summary = ref.watch(rewardsSummaryProvider).valueOrNull;
    if (summary == null) return const SizedBox.shrink();
    final dark = Theme.of(context).brightness == Brightness.dark;
    final label = rupees(summary.walletBalance);
    return Semantics(
      button: true,
      label: 'Pezvo wallet, $label',
      excludeSemantics: true,
      child: InkWell(
        onTap: () => context.push('/wallet'),
        borderRadius: BorderRadius.circular(22),
        child: Container(
          constraints: const BoxConstraints(minHeight: 36),
          padding: const EdgeInsets.fromLTRB(5, 4, 11, 4),
          decoration: BoxDecoration(
            color: dark ? context.colors.surface : AppColors.primary,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: AppColors.gold, width: 1.5),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const GoldCoin(size: 22),
              const SizedBox(width: 6),
              Text(
                label,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 13.5,
                  color: Colors.white,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ─── Scratch card ────────────────────────────────────────────────────────────

/// The newest unrevealed scratch card (one per delivered order), shown on
/// home. Scratching reveals it through the API; wallet wins land in the
/// wallet straight away.
class DeliveredScratchCard extends ConsumerWidget {
  const DeliveredScratchCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cards = ref.watch(scratchCardsProvider).valueOrNull ?? const [];
    final card = cards.where((c) => !c.isRevealed).firstOrNull;
    if (card == null) return const SizedBox.shrink();
    return ScratchCardPanel(card: card);
  }
}

class ScratchCardPanel extends ConsumerStatefulWidget {
  const ScratchCardPanel({super.key, required this.card});
  final ScratchCardModel card;

  @override
  ConsumerState<ScratchCardPanel> createState() => _ScratchCardPanelState();
}

class _ScratchCardPanelState extends ConsumerState<ScratchCardPanel> {
  ScratchRevealModel? _result;
  String? _error;
  bool _revealing = false;
  bool _cleared = false;

  Future<void> _reveal() async {
    if (_revealing || _result != null) return;
    setState(() => _revealing = true);
    final res = await ref
        .read(rewardsRepositoryProvider)
        .revealScratchCard(widget.card.id);
    if (!mounted) return;
    setState(() {
      _revealing = false;
      if (res.isSuccess && res.data != null) {
        _result = res.data;
      } else {
        _error = res.errorMessage;
      }
    });
    refreshEngagement(ref);
  }

  void _done() {
    setState(() => _cleared = true);
    ref.invalidate(scratchCardsProvider);
    ref.invalidate(homeMomentProvider);
  }

  String get _headline {
    final r = _result;
    if (r == null) return '';
    final v = r.rewardValue;
    return switch (r.rewardType) {
      'WalletCredit' || '5' => '+${rupees(v)}',
      'BonusCoins' || '3' => '+${v.round()} coins',
      'PercentDiscount' || '0' => '${v.round()}% off',
      'FlatDiscount' || '1' => '${rupees(v)} off',
      'BetterLuck' || '4' => 'Better luck next time',
      _ => r.message,
    };
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return GoldEdge(
      radius: 20,
      child: Container(
        color: c.surface,
        padding: const EdgeInsets.all(14),
        child: Column(
          children: [
            Text(
              widget.card.orderNumber == null
                  ? 'Your scratch card'
                  : 'Scratch card · ${widget.card.orderNumber}',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: c.textSecondary,
              ),
            ),
            const SizedBox(height: 10),
            AspectRatio(
              aspectRatio: 2.1,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Container(
                      color: GoldTones.tint.withValues(
                        alpha:
                            Theme.of(context).brightness == Brightness.dark
                                ? .12
                                : 1,
                      ),
                      alignment: Alignment.center,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child:
                          _error != null
                              ? Text(
                                _error!,
                                textAlign: TextAlign.center,
                                style: TextStyle(color: c.textSecondary),
                              )
                              : _result == null
                              ? const SizedBox(
                                width: 24,
                                height: 24,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                              : Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    _headline,
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 26,
                                      fontWeight: FontWeight.w700,
                                      color: GoldTones.text(context),
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    _result!.message,
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      color: c.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                    ),
                    if (!_cleared)
                      _ScratchLayer(
                        onStart: _reveal,
                        onMostlyScratched: () {
                          if (_result != null || _error != null) _done();
                        },
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            if (!_cleared)
              TextButton(
                onPressed: () async {
                  await _reveal();
                  if (mounted) _done();
                },
                style: TextButton.styleFrom(minimumSize: const Size(44, 40)),
                child: const Text('Tap to reveal instead'),
              )
            else
              Text(
                'Rewards land in your wallet straight away',
                style: TextStyle(fontSize: 12, color: c.textSecondary),
              ),
          ],
        ),
      ),
    );
  }
}

/// Gold foil you drag a finger across. Reports when ~45% is scratched.
class _ScratchLayer extends StatefulWidget {
  const _ScratchLayer({required this.onStart, required this.onMostlyScratched});
  final VoidCallback onStart;
  final VoidCallback onMostlyScratched;

  @override
  State<_ScratchLayer> createState() => _ScratchLayerState();
}

class _ScratchLayerState extends State<_ScratchLayer> {
  final _points = <Offset>[];
  final _cells = <int>{};
  bool _started = false;
  bool _reported = false;
  static const _grid = 12;

  void _add(Offset p, Size size) {
    if (!_started) {
      _started = true;
      widget.onStart();
    }
    setState(() => _points.add(p));
    final cx = (p.dx / size.width * _grid).floor().clamp(0, _grid - 1);
    final cy = (p.dy / size.height * _grid).floor().clamp(0, _grid - 1);
    _cells.add(cy * _grid + cx);
    if (!_reported && _cells.length > _grid * _grid * .45) {
      _reported = true;
      widget.onMostlyScratched();
    }
  }

  @override
  void didUpdateWidget(covariant _ScratchLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The result may arrive after the finger already scratched most of it.
    if (_reported) widget.onMostlyScratched();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder:
          (context, box) => GestureDetector(
            onPanStart: (d) => _add(d.localPosition, box.biggest),
            onPanUpdate: (d) => _add(d.localPosition, box.biggest),
            child: CustomPaint(
              size: box.biggest,
              painter: _FoilPainter(_points),
              child: IgnorePointer(
                child: Center(
                  child: Opacity(
                    opacity: _points.isEmpty ? 1 : 0,
                    child: const Text(
                      'Scratch to reveal',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: GoldTones.deep,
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

class _FoilPainter extends CustomPainter {
  _FoilPainter(this.points);
  final List<Offset> points;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.saveLayer(rect, Paint());
    canvas.drawRect(rect, Paint()..color = AppColors.gold);
    final stripe = Paint()..color = const Color(0xFFE3BD7D);
    for (double x = -size.height; x < size.width; x += 18) {
      canvas.drawPath(
        Path()
          ..moveTo(x, size.height)
          ..lineTo(x + 9, size.height)
          ..lineTo(x + 9 + size.height, 0)
          ..lineTo(x + size.height, 0)
          ..close(),
        stripe,
      );
    }
    final clear =
        Paint()
          ..blendMode = BlendMode.clear
          ..strokeWidth = 34
          ..strokeCap = StrokeCap.round;
    for (var i = 0; i < points.length; i++) {
      canvas.drawCircle(points[i], 17, clear);
      if (i > 0 && (points[i] - points[i - 1]).distance < 60) {
        canvas.drawLine(points[i - 1], points[i], clear);
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _FoilPainter old) => true;
}

// ─── Reward tiles: passport + savings ───────────────────────────────────────

class EngagementTiles extends ConsumerWidget {
  const EngagementTiles({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final summary = ref.watch(rewardsSummaryProvider).valueOrNull;
    if (summary == null) return const SizedBox.shrink();
    final c = context.colors;
    final need = summary.passportRequired;
    final have = math.min(summary.passportEarned, need);

    Widget tile({
      required String label,
      required Widget body,
      required String foot,
      required VoidCallback onTap,
    }) => Expanded(
      child: Semantics(
        button: true,
        label: '$label. $foot',
        child: Material(
          color: c.surface,
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(16),
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: c.cardBorder),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: c.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  // Same height in both tiles so the middle and foot line up.
                  SizedBox(
                    height: 28,
                    child: Align(alignment: Alignment.centerLeft, child: body),
                  ),
                  const Spacer(),
                  const SizedBox(height: 6),
                  Text(
                    foot,
                    style: TextStyle(fontSize: 12, color: c.textSecondary),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          tile(
            label: 'Wardrobe passport',
            body: Row(
              children: [
                for (var i = 0; i < need; i++) ...[
                  if (i > 0) const SizedBox(width: 4),
                  Container(
                    width: 22,
                    height: 22,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: i < have ? AppColors.gold : c.cardBorder,
                        width: 1.5,
                      ),
                    ),
                    child:
                        i < have
                            ? Icon(
                              Icons.check_rounded,
                              size: 13,
                              color: GoldTones.text(context),
                            )
                            : null,
                  ),
                ],
              ],
            ),
            foot:
                have >= need
                    ? 'Free order unlocked'
                    : '${need - have} more to a free order',
            onTap: () => context.push('/rewards/passport'),
          ),
          // Savings jar (web admin → Settings can switch it off).
          if (ref.watch(appConfigProvider).savingsJarEnabled) ...[
            const SizedBox(width: 10),
            tile(
              label: 'Savings jar',
              body: Row(
                children: [
                  SavingsJar(saved: summary.savedTotal, size: 28),
                  const SizedBox(width: 8),
                  Text(
                    rupees(summary.savedTotal),
                    style: TextStyle(
                      fontSize: 20,
                      height: 1,
                      fontWeight: FontWeight.w700,
                      color: GoldTones.text(context),
                    ),
                  ),
                ],
              ),
              foot:
                  summary.savedTotal <= 0
                      ? 'Coupons and coins fill it'
                      : 'Next jar at ${rupees(SavingsJar.nextStep(summary.savedTotal))}',
              onTap: () => context.push('/wallet'),
            ),
          ],
        ],
      ),
    );
  }
}
