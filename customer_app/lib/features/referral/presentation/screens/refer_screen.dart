import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:pezvo_app/core/widgets/loading_overlay.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../../core/providers/app_config_provider.dart';
import '../../../../core/services/install_attribution.dart';
import '../providers/referral_provider.dart';
import '../../data/referral_repository.dart';
import '../../domain/models/referral_model.dart';
import 'package:pezvo_app/core/theme/app_color_scheme.dart';

const _appStoreUrl = 'https://apps.apple.com/app/id6845356802';

/// The referral rules to show: from the API when it sent them, else from
/// admin config (Settings → Rewards (₹)). Never hard-coded.
class ReferralRules {
  const ReferralRules({
    required this.rewardRupees,
    required this.friendRewardRupees,
    required this.minOrderRupees,
    required this.creditOn,
    required this.welcomeRupees,
  });
  final int rewardRupees;
  final int friendRewardRupees;
  final int minOrderRupees;
  final String creditOn;
  final int welcomeRupees;

  factory ReferralRules.from(AppConfigState c, [ReferralFriendsModel? f]) =>
      ReferralRules(
        rewardRupees: f?.rewardRupees ?? c.referralRewardRupees,
        friendRewardRupees:
            f?.friendRewardRupees ?? c.referralFriendRewardRupees,
        minOrderRupees: f?.minOrderRupees ?? c.referralMinOrderRupees,
        creditOn: f?.creditOn ?? c.referralCreditOn,
        welcomeRupees: c.welcomeWalletAmount,
      );

  /// "Get ₹100 for every friend who orders".
  String get headline => 'Get ₹$rewardRupees for every friend who orders';

  /// "Your friend gets ₹300 welcome money. You get ₹100 when …".
  String get subline {
    final friend =
        welcomeRupees > 0
            ? 'Your friend gets ₹$welcomeRupees welcome money. '
            : friendRewardRupees > 0
            ? 'Your friend gets ₹$friendRewardRupees. '
            : '';
    final when =
        creditOn == 'placed'
            ? 'when they place an order of ₹$minOrderRupees or more'
            : 'once their order of ₹$minOrderRupees+ is delivered';
    return '${friend}You get ₹$rewardRupees $when.';
  }
}

/// What "Share on WhatsApp" sends: the admin text (refer_share_text, with
/// {code}) when set, else a built-in text with the configured amounts. The
/// Android link carries the code in the install referrer so the friend's
/// signup fills it in.
String referralShareText({
  required String code,
  required ReferralRules rules,
  String? template,
}) {
  final links =
      'Android: ${referralInstallLink(code)}\n'
      'iPhone: $_appStoreUrl';
  final t = template?.trim();
  if (t != null && t.isNotEmpty && t.contains('{code}')) {
    return '${t.replaceAll('{code}', code)}\n\n$links';
  }
  final welcome =
      rules.welcomeRupees > 0
          ? ' and get ₹${rules.welcomeRupees} welcome money in your Pezvo Cash'
          : '';
  return 'Hey! I use Pezvo for laundry pickup & delivery \u{1F455}\u2728\n\n'
      'Sign up with my code $code$welcome.\n\n'
      '$links';
}

/// Friendly nudge for a friend who joined but hasn't ordered yet.
String referralReminderText({
  required String friendName,
  required String code,
}) =>
    'Hi $friendName! Your Pezvo welcome money is waiting in your Pezvo Cash. '
    'Book your first laundry pickup and use it \u{1F455}\u2728\n'
    'Android: ${referralInstallLink(code)}\n'
    'iPhone: $_appStoreUrl';

/// Opens WhatsApp with [text] ready to send (no phone number needed: the
/// customer picks the chat). Falls back to the system share sheet.
Future<void> shareOnWhatsApp(String text) async {
  final uri = Uri.parse('https://wa.me/?text=${Uri.encodeComponent(text)}');
  try {
    if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
  } catch (_) {}
  await Share.share(text);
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

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(referralProvider);
    final config = ref.watch(appConfigProvider);
    final friends = state.friends;
    final rules = ReferralRules.from(config, friends);
    final code =
        (state.stats?.code.isNotEmpty ?? false)
            ? state.stats!.code
            : (friends?.referralCode ?? '');
    final c = context.colors;
    final friendCount = friends?.friends.length ?? state.history.length;

    return Scaffold(
      backgroundColor: c.background,
      body: SafeArea(
        child: Column(
          children: [
            // ── App bar: ← Refer & Earn ──
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              decoration: BoxDecoration(
                color: c.surface,
                border: Border(
                  bottom: BorderSide(color: c.divider, width: 0.5),
                ),
              ),
              child: Row(
                children: [
                  GestureDetector(
                    onTap: () => context.pop(),
                    child: Text(
                      '\u2190',
                      style: TextStyle(fontSize: 20, color: c.textSecondary),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    'Refer & Earn',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: c.textPrimary,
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
                        color: c.primary,
                        backgroundColor: c.surface,
                        onRefresh:
                            () => ref.read(referralProvider.notifier).refresh(),
                        child: SingleChildScrollView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              // ── Hero ──
                              const SizedBox(height: 24),
                              const Center(
                                child: Text(
                                  '\u{1F381}',
                                  style: TextStyle(fontSize: 40),
                                ),
                              ),
                              const SizedBox(height: 10),
                              Text(
                                rules.headline,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 19,
                                  fontWeight: FontWeight.w800,
                                  color: c.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                rules.subline,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 13,
                                  color: c.textSecondary,
                                  height: 1.5,
                                ),
                              ),
                              const SizedBox(height: 20),

                              // ── Referral code card (dashed teal border) ──
                              GestureDetector(
                                onTap: () {
                                  if (code.isEmpty) return;
                                  Clipboard.setData(ClipboardData(text: code));
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text('Referral code copied!'),
                                      behavior: SnackBarBehavior.floating,
                                      duration: Duration(seconds: 2),
                                    ),
                                  );
                                },
                                child: CustomPaint(
                                  painter: _DashedBorderPainter(
                                    color: c.primary,
                                    strokeWidth: 2,
                                    dashWidth: 6,
                                    dashGap: 4,
                                    borderRadius: 14,
                                  ),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 16,
                                    ),
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(14),
                                      color: c.primary.withValues(alpha: 0.04),
                                    ),
                                    child: Column(
                                      children: [
                                        Text(
                                          'YOUR CODE · TAP TO COPY',
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w600,
                                            color: c.textSecondary,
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
                                            color: c.primary,
                                            letterSpacing: 2,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 14),

                              // ── Share on WhatsApp ──
                              SizedBox(
                                height: 50,
                                child: FilledButton.icon(
                                  key: const Key('refer-share'),
                                  onPressed:
                                      code.isEmpty
                                          ? null
                                          : () => shareOnWhatsApp(
                                            referralShareText(
                                              code: code,
                                              rules: rules,
                                              template: config.referShareText,
                                            ),
                                          ),
                                  style: FilledButton.styleFrom(
                                    backgroundColor: const Color(0xFF1FA855),
                                    foregroundColor: Colors.white,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    textStyle: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  icon: const Icon(Icons.chat_rounded),
                                  label: const Text('Share on WhatsApp'),
                                ),
                              ),
                              const SizedBox(height: 18),

                              // ── Earned / On hold ──
                              Row(
                                children: [
                                  Expanded(
                                    child: _SummaryBox(
                                      label: 'Earned',
                                      amount: friends?.totalEarnedRupees ?? 0,
                                      color: const Color(0xFF059669),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: _SummaryBox(
                                      label: 'On hold',
                                      amount: friends?.onHoldRupees ?? 0,
                                      color: const Color(0xFFD97706),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              TextButton(
                                key: const Key('see-my-friends'),
                                onPressed:
                                    () => Navigator.of(context).push(
                                      MaterialPageRoute(
                                        builder: (_) => const MyFriendsScreen(),
                                      ),
                                    ),
                                style: TextButton.styleFrom(
                                  minimumSize: const Size(44, 44),
                                ),
                                child: Text(
                                  'See my friends ($friendCount) \u2192',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 10),

                              // ── Friend's code (new customers) ──
                              ApplyFriendCodeCard(ownCode: code),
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

class _SummaryBox extends StatelessWidget {
  const _SummaryBox({
    required this.label,
    required this.amount,
    required this.color,
  });
  final String label;
  final int amount;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 14),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .08),
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: color.withValues(alpha: .35)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: color,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          '₹$amount',
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w800,
            color: color,
          ),
        ),
      ],
    ),
  );
}

// ─── My friends ──────────────────────────────────────────────────────────────

/// One card per friend with the reward status from the API.
class MyFriendsScreen extends ConsumerWidget {
  const MyFriendsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(referralProvider);
    final config = ref.watch(appConfigProvider);
    final friends = state.friends;
    final rules = ReferralRules.from(config, friends);
    final list = friends?.friends ?? const <ReferralFriend>[];
    final code = state.stats?.code ?? friends?.referralCode ?? '';
    final c = context.colors;
    return Scaffold(
      backgroundColor: c.background,
      appBar: AppBar(
        backgroundColor: c.background,
        elevation: 0,
        title: Text(
          'My friends',
          style: TextStyle(
            fontSize: 19,
            fontWeight: FontWeight.w700,
            color: c.textPrimary,
          ),
        ),
      ),
      body: RefreshIndicator(
        onRefresh: () => ref.read(referralProvider.notifier).refresh(),
        child:
            list.isEmpty
                ? ListView(children: const [_EmptyReferrals()])
                : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
                  itemCount: list.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder:
                      (_, i) =>
                          FriendCard(friend: list[i], rules: rules, code: code),
                ),
      ),
    );
  }
}

class FriendCard extends StatelessWidget {
  const FriendCard({
    super.key,
    required this.friend,
    required this.rules,
    this.code = '',
  });
  final ReferralFriend friend;
  final ReferralRules rules;
  final String code;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final f = friend;
    final color =
        f.isCredited
            ? const Color(0xFF059669)
            : f.isRejected
            ? const Color(0xFFDC2626)
            : f.status == FriendStatus.waitingCheck
            ? const Color(0xFF2563EB)
            : const Color(0xFFD97706);
    final chip =
        f.isCredited
            ? 'Earned ₹${f.rewardRupees}'
            : f.isRejected
            ? 'Not rewarded'
            : f.status == FriendStatus.waitingCheck
            ? 'Checking'
            : 'On hold ₹${f.rewardRupees}';
    final line = friendStatusLine(
      f,
      minOrderRupees: rules.minOrderRupees,
      creditOn: rules.creditOn,
      formatDate: (d) => DateFormat('d MMM').format(d),
    );
    final initial = f.name.isNotEmpty ? f.name[0].toUpperCase() : '?';
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: c.border, width: .8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 17,
                backgroundColor: color.withValues(alpha: .1),
                child: Text(
                  initial,
                  style: TextStyle(fontWeight: FontWeight.w700, color: color),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      f.name,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: c.textPrimary,
                      ),
                    ),
                    if (f.joinedAt != null)
                      Text(
                        'Joined ${DateFormat('d MMM').format(f.joinedAt!)}',
                        style: TextStyle(fontSize: 11, color: c.textHint),
                      ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: .1),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  chip,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: color,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            line,
            style: TextStyle(
              fontSize: 12.5,
              height: 1.4,
              color: c.textSecondary,
            ),
          ),
          if (f.status == FriendStatus.joinedNoOrder) ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed:
                  () => shareOnWhatsApp(
                    referralReminderText(friendName: f.firstName, code: code),
                  ),
              icon: const Icon(Icons.chat_rounded, size: 18),
              label: Text('Remind ${f.firstName} on WhatsApp'),
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFF1FA855),
                side: const BorderSide(color: Color(0xFF1FA855)),
                minimumSize: const Size(44, 40),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ─── Apply a friend's code ───────────────────────────────────────────────────

/// "Have a friend's code?" — a new customer enters the code that referred
/// them (also offered at signup). The server refuses it after the first
/// order, twice, or for their own code, and says why.
class ApplyFriendCodeCard extends ConsumerStatefulWidget {
  final String ownCode;

  const ApplyFriendCodeCard({super.key, this.ownCode = ''});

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
    final rules = ReferralRules.from(ref.watch(appConfigProvider));
    final referrer = ref.read(referralRepositoryProvider).lastReferrerName;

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
                      referralWelcomeText(
                        welcomeRupees: rules.welcomeRupees,
                        referrerFirstName: referrer,
                      ),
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
                      'Add it before your first order. Your friend gets '
                      '₹${rules.rewardRupees} when you order ₹${rules.minOrderRupees} or more.',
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
              'Share your code to start earning Pezvo Cash',
              style: TextStyle(fontSize: 11, color: context.colors.textHint),
            ),
          ],
        ),
      ),
    );
  }
}

/// "Welcome! ₹300 is in your Pezvo Cash. Riya invited you." Without a
/// referrer name: just the welcome text.
String referralWelcomeText({
  required int welcomeRupees,
  String? referrerFirstName,
}) {
  final welcome =
      welcomeRupees > 0
          ? 'Welcome! ₹$welcomeRupees is in your Pezvo Cash.'
          : 'Welcome to Pezvo! Your friend\u2019s code is added.';
  final name = referrerFirstName?.trim();
  return name == null || name.isEmpty ? welcome : '$welcome $name invited you.';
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
