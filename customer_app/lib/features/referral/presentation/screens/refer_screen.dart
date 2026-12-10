import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:pezvo_app/core/widgets/loading_overlay.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';
import 'package:pezvo_app/core/constants/app_colors.dart';
import '../../../../core/providers/app_config_provider.dart';
import '../../../../core/services/install_attribution.dart';
import '../providers/referral_provider.dart';
import '../../data/referral_repository.dart';
import '../../domain/models/referral_model.dart';
import 'package:pezvo_app/core/theme/app_color_scheme.dart';

const _appStoreUrl = 'https://apps.apple.com/app/id6780192938';

/// What "Share Code" sends: the code, the real reward from admin settings
/// (referral_bonus_coins), and store links. The Android link carries the code
/// in the install referrer so the friend's signup fills it in.
String referralShareText({
  required String code,
  required int bonusCoins,
  required double coinValueRupees,
}) {
  final rupees = (bonusCoins * coinValueRupees).toStringAsFixed(0);
  return 'Hey! I use Pezvo for laundry pickup & delivery \u{1F455}\u2728\n\n'
      'Sign up with my code $code and we both get $bonusCoins Pezvo coins '
      '(\u20B9$rupees) when your first order is delivered.\n\n'
      'Android: ${referralInstallLink(code)}\n'
      'iPhone: $_appStoreUrl';
}

class ReferScreen extends ConsumerStatefulWidget {
  const ReferScreen({super.key});

  @override
  ConsumerState<ReferScreen> createState() => _ReferScreenState();
}

class _ReferScreenState extends ConsumerState<ReferScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(referralProvider.notifier).load();
    });
  }

  void _shareCode(String code, int bonusCoins, double coinRate) {
    Share.share(
      referralShareText(
        code: code,
        bonusCoins: bonusCoins,
        coinValueRupees: coinRate,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(referralProvider);
    final config = ref.watch(appConfigProvider);
    final bonusCoins = config.referralBonusCoins;
    final coinRate = config.coinValueRupees;
    final code = state.stats?.code ?? '';
    final rupeeValue = (bonusCoins * coinRate).toStringAsFixed(0);

    return Scaffold(
      backgroundColor: context.colors.background,
      body: SafeArea(
        child: Column(
          children: [
            // ── App bar: ← Refer & Earn ──
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              decoration: BoxDecoration(
                color: context.colors.surface,
                border: Border(
                  bottom: BorderSide(color: context.colors.divider, width: 0.5),
                ),
              ),
              child: Row(
                children: [
                  GestureDetector(
                    onTap: () => context.pop(),
                    child: Text(
                      '\u2190',
                      style: TextStyle(
                        fontSize: 20,
                        color: context.colors.textSecondary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    'Refer & Earn',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: context.colors.textPrimary,
                    ),
                  ),
                ],
              ),
            ),

            // ── Body ──
            Expanded(
              child:
                  state.isLoading
                      ? const Center(
                        child: AppLoader(message: 'Loading your referrals…'),
                      )
                      : RefreshIndicator(
                        color: context.colors.primary,
                        backgroundColor: context.colors.surface,
                        onRefresh:
                            () => ref.read(referralProvider.notifier).refresh(),
                        child: SingleChildScrollView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              // ── Hero: gift + Give/Get + description ──
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 28,
                                  horizontal: 16,
                                ),
                                child: Center(
                                  child: Column(
                                    children: [
                                      const Text(
                                        '\u{1F381}',
                                        style: TextStyle(fontSize: 40),
                                      ),
                                      const SizedBox(height: 10),
                                      Text(
                                        'Give \u20B9$rupeeValue, Get \u20B9$rupeeValue',
                                        style: TextStyle(
                                          fontSize: 18,
                                          fontWeight: FontWeight.w700,
                                          color: context.colors.textPrimary,
                                        ),
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        'Share your code. Both you and your friend\nget $bonusCoins coins (\u20B9$rupeeValue) once their first order is delivered.',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: context.colors.textSecondary,
                                          height: 1.5,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),

                              // ── Referral code card (dashed teal border) ──
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                ),
                                child: GestureDetector(
                                  onTap: () {
                                    if (code.isNotEmpty) {
                                      Clipboard.setData(
                                        ClipboardData(text: code),
                                      );
                                      ScaffoldMessenger.of(
                                        context,
                                      ).showSnackBar(
                                        const SnackBar(
                                          content: Text(
                                            'Referral code copied!',
                                          ),
                                          behavior: SnackBarBehavior.floating,
                                          duration: Duration(seconds: 2),
                                        ),
                                      );
                                    }
                                  },
                                  child: CustomPaint(
                                    painter: _DashedBorderPainter(
                                      color: context.colors.primary,
                                      strokeWidth: 2,
                                      dashWidth: 6,
                                      dashGap: 4,
                                      borderRadius: 14,
                                    ),
                                    child: Container(
                                      width: double.infinity,
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 16,
                                      ),
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(14),
                                        color: context.colors.primary
                                            .withOpacity(0.04),
                                      ),
                                      child: Column(
                                        children: [
                                          Text(
                                            'YOUR REFERRAL CODE',
                                            style: TextStyle(
                                              fontSize: 10,
                                              fontWeight: FontWeight.w600,
                                              color:
                                                  context.colors.textSecondary,
                                              letterSpacing: 0.5,
                                            ),
                                          ),
                                          const SizedBox(height: 6),
                                          Text(
                                            code.isNotEmpty
                                                ? code
                                                : '\u2022\u2022\u2022\u2022\u2022\u2022',
                                            style: TextStyle(
                                              fontSize: 22,
                                              fontWeight: FontWeight.w700,
                                              color: context.colors.primary,
                                              letterSpacing: 2,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),

                              const SizedBox(height: 16),

                              // ── Share Code button ──
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                ),
                                child: GestureDetector(
                                  onTap:
                                      code.isNotEmpty
                                          ? () => _shareCode(
                                            code,
                                            bonusCoins,
                                            coinRate,
                                          )
                                          : null,
                                  child: Container(
                                    width: double.infinity,
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 14,
                                    ),
                                    decoration: BoxDecoration(
                                      gradient: LinearGradient(
                                        colors: [
                                          AppColors.brandBlue,
                                          AppColors.brandBlueDark,
                                        ],
                                        begin: Alignment.topLeft,
                                        end: Alignment.bottomRight,
                                      ),
                                      borderRadius: BorderRadius.circular(12),
                                      boxShadow: [
                                        BoxShadow(
                                          color: context.colors.primary
                                              .withOpacity(0.25),
                                          blurRadius: 14,
                                          offset: const Offset(0, 4),
                                        ),
                                      ],
                                    ),
                                    child: const Text(
                                      'Share Code \u{1F517}',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w600,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                ),
                              ),

                              const SizedBox(height: 16),

                              // ── Friend's code (new customers) ──
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                ),
                                child: ApplyFriendCodeCard(
                                  bonusCoins: bonusCoins,
                                  ownCode: code,
                                ),
                              ),

                              const SizedBox(height: 24),

                              // ── YOUR REFERRALS section ──
                              Padding(
                                padding: EdgeInsets.symmetric(horizontal: 16),
                                child: Text(
                                  'YOUR REFERRALS',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: context.colors.textHint,
                                    letterSpacing: 0.6,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 8),

                              // ── Referral list card ──
                              Container(
                                margin: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                ),
                                decoration: BoxDecoration(
                                  color: context.colors.surface,
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: context.colors.border,
                                    width: 0.8,
                                  ),
                                ),
                                child:
                                    state.history.isEmpty
                                        ? _EmptyReferrals()
                                        : Column(
                                          children: [
                                            for (
                                              int i = 0;
                                              i < state.history.length;
                                              i++
                                            ) ...[
                                              _ReferralRow(
                                                entry: state.history[i],
                                              ),
                                              if (i < state.history.length - 1)
                                                Divider(
                                                  height: 1,
                                                  thickness: 0.5,
                                                  color: context.colors.divider,
                                                  indent: 14,
                                                  endIndent: 14,
                                                ),
                                            ],
                                          ],
                                        ),
                              ),

                              const SizedBox(height: 32),
                            ],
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

// ─── Apply a friend's code ───────────────────────────────────────────────────

/// "Have a friend's code?" — a new customer enters the code that referred
/// them (also offered at signup). The server refuses it after the first
/// order, twice, or for their own code, and says why.
class ApplyFriendCodeCard extends ConsumerStatefulWidget {
  final int bonusCoins;
  final String ownCode;

  const ApplyFriendCodeCard({
    super.key,
    required this.bonusCoins,
    this.ownCode = '',
  });

  @override
  ConsumerState<ApplyFriendCodeCard> createState() =>
      _ApplyFriendCodeCardState();
}

class _ApplyFriendCodeCardState extends ConsumerState<ApplyFriendCodeCard> {
  final _controller = TextEditingController();
  bool _open = false;
  String? _localError;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _apply() async {
    final code = normalizeReferralCode(_controller.text);
    if (code.length != 8) {
      setState(() => _localError = 'Referral codes have 8 letters and numbers');
      return;
    }
    if (widget.ownCode.isNotEmpty && code == widget.ownCode.toUpperCase()) {
      setState(
        () =>
            _localError =
                'That\u2019s your own code \u2014 share it with friends',
      );
      return;
    }
    setState(() => _localError = null);
    FocusManager.instance.primaryFocus?.unfocus();
    await ref.read(referralProvider.notifier).applyCode(code);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(referralProvider);
    final error = _localError ?? state.applyError;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: context.colors.border, width: 0.8),
      ),
      child:
          state.applySuccess != null
              ? Row(
                children: [
                  Icon(Icons.check_circle_rounded, color: context.colors.green),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Friend\u2019s code added. You both get ${widget.bonusCoins} coins when your first order is delivered.',
                      style: TextStyle(
                        fontSize: 12,
                        color: context.colors.textPrimary,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              )
              : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => setState(() => _open = !_open),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Have a friend\u2019s code?',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: context.colors.textPrimary,
                            ),
                          ),
                        ),
                        Icon(
                          _open
                              ? Icons.keyboard_arrow_up_rounded
                              : Icons.keyboard_arrow_down_rounded,
                          color: context.colors.textSecondary,
                        ),
                      ],
                    ),
                  ),
                  if (_open) ...[
                    const SizedBox(height: 4),
                    Text(
                      'Add it before your first order to get ${widget.bonusCoins} coins after it\u2019s delivered.',
                      style: TextStyle(
                        fontSize: 11,
                        color: context.colors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            key: const Key('friend-code-field'),
                            controller: _controller,
                            textCapitalization: TextCapitalization.characters,
                            maxLength: 12,
                            onSubmitted: (_) => _apply(),
                            decoration: InputDecoration(
                              hintText: 'e.g. TE8U87YG',
                              counterText: '',
                              isDense: true,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        FilledButton(
                          key: const Key('friend-code-apply'),
                          onPressed: state.applyLoading ? null : _apply,
                          child: Text(state.applyLoading ? '\u2026' : 'Apply'),
                        ),
                      ],
                    ),
                    if (error != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        error,
                        style: TextStyle(
                          fontSize: 11,
                          color: context.colors.red,
                        ),
                      ),
                    ],
                  ],
                ],
              ),
    );
  }
}

// ─── Empty referrals placeholder ─────────────────────────────────────────────

class _EmptyReferrals extends StatelessWidget {
  const _EmptyReferrals();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 16),
      child: Center(
        child: Column(
          children: [
            Text('\u{1F465}', style: TextStyle(fontSize: 28)),
            SizedBox(height: 8),
            Text(
              'No referrals yet',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: context.colors.textSecondary,
              ),
            ),
            SizedBox(height: 4),
            Text(
              'Share your code to start earning coins',
              style: TextStyle(fontSize: 11, color: context.colors.textHint),
            ),
          ],
        ),
      ),
    );
  }
}

// ─── Referral row matching mockup ────────────────────────────────────────────

class _ReferralRow extends StatelessWidget {
  final ReferralHistory entry;

  const _ReferralRow({required this.entry});

  @override
  Widget build(BuildContext context) {
    final initial =
        entry.referredUserName.isNotEmpty
            ? entry.referredUserName[0].toUpperCase()
            : '?';

    final isCompleted = entry.isPaid;
    final statusLabel = isCompleted ? '\u2713 Completed' : 'Pending';
    final statusColor =
        isCompleted ? const Color(0xFF059669) : const Color(0xFFD97706);
    final avatarBg =
        isCompleted
            ? const Color(0xFF059669).withOpacity(0.1)
            : const Color(0xFFD97706).withOpacity(0.1);

    String subtitle;
    if (isCompleted) {
      subtitle = 'Joined ${_formatDate(entry.createdAt)}';
    } else {
      subtitle = 'Waiting for their first delivery';
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          // Avatar circle
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(shape: BoxShape.circle, color: avatarBg),
            child: Center(
              child: Text(
                initial,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: statusColor,
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),

          // Name + subtitle
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  entry.referredUserName,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: context.colors.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: 11,
                    color: context.colors.textSecondary,
                  ),
                ),
              ],
            ),
          ),

          // Status chip
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: statusColor.withOpacity(0.1),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              statusLabel,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: statusColor,
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _formatDate(DateTime? date) {
    if (date == null) return '';
    try {
      return DateFormat('d MMM').format(date);
    } catch (_) {
      return '';
    }
  }
}

// ─── Dashed border painter ───────────────────────────────────────────────────

class _DashedBorderPainter extends CustomPainter {
  final Color color;
  final double strokeWidth;
  final double dashWidth;
  final double dashGap;
  final double borderRadius;

  _DashedBorderPainter({
    required this.color,
    required this.strokeWidth,
    required this.dashWidth,
    required this.dashGap,
    required this.borderRadius,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint =
        Paint()
          ..color = color
          ..strokeWidth = strokeWidth
          ..style = PaintingStyle.stroke;

    final rrect = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, 0, size.width, size.height),
      Radius.circular(borderRadius),
    );

    final path = Path()..addRRect(rrect);
    final metrics = path.computeMetrics();

    for (final metric in metrics) {
      double distance = 0;
      while (distance < metric.length) {
        final nextDash = math.min(distance + dashWidth, metric.length);
        canvas.drawPath(metric.extractPath(distance, nextDash), paint);
        distance = nextDash + dashGap;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedBorderPainter old) =>
      color != old.color || strokeWidth != old.strokeWidth;
}
