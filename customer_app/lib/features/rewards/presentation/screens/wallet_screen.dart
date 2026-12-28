import 'package:dio/dio.dart';
import '../../../referral/presentation/providers/referral_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/theme/app_color_scheme.dart';
import '../../../../core/widgets/gold.dart';
import '../../../../core/providers/app_config_provider.dart';
import '../../../../core/network/dio_client.dart';
import '../../../../core/constants/api_constants.dart';
import '../../../../core/services/analytics.dart';
import '../../data/engagement.dart';

/// Pezvo Cash: one rupee balance. Every reward lands here (cashback, golden
/// hour, referrals, scratch cards, games, daily check-in, welcome money,
/// converted coins) and it is used at checkout.
class WalletScreen extends ConsumerWidget {
  const WalletScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final wallet = ref.watch(walletProvider);
    final config = ref.watch(appConfigProvider);
    final onHold =
        ref.watch(referralFriendsProvider).valueOrNull?.onHoldRupees ?? 0;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final w = wallet.valueOrNull;
    final perOrder = w?.maxRupeesPerOrder ?? config.walletMaxRupeesPerOrder;
    final perOrderPct =
        w?.maxPercentPerOrder ?? config.walletMaxPercentPerOrder;
    final limit =
        perOrder > 0 && perOrderPct > 0
            ? 'Up to ${perOrderPct.toStringAsFixed(0)}% of the bill, max ${rupees(perOrder)} per order'
            : perOrder > 0
            ? 'Up to ${rupees(perOrder)} on each order'
            : perOrderPct > 0
            ? 'Up to ${perOrderPct.toStringAsFixed(0)}% of each bill'
            : 'Used automatically at checkout';

    return Scaffold(
      backgroundColor: c.background,
      appBar: AppBar(
        backgroundColor: c.background,
        elevation: 0,
        title: Text(
          'Pezvo Cash',
          style: TextStyle(
            fontSize: 19,
            fontWeight: FontWeight.w700,
            color: c.textPrimary,
          ),
        ),
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          refreshEngagement(ref);
          ref.invalidate(referralFriendsProvider);
          await ref.read(walletProvider.future);
        },
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
          children: [
            GoldEdge(
              child: Container(
                color: dark ? const Color(0xFF0F2F36) : AppColors.primary,
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'You can use',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: GoldTones.light,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      w == null ? '—' : rupees(w.balance),
                      style: const TextStyle(
                        fontSize: 36,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -.5,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      limit,
                      style: TextStyle(
                        fontSize: 13,
                        color: Colors.white.withValues(alpha: .85),
                      ),
                    ),
                    if (w != null &&
                        w.welcomeRemaining >= 1 &&
                        w.welcomeExpiresAt != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Welcome money ${rupees(w.welcomeRemaining)} · use by '
                        '${_shortDate(w.welcomeExpiresAt!)}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: GoldTones.light,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            if (onHold > 0) ...[
              const SizedBox(height: 10),
              InkWell(
                onTap: () => context.push('/referral'),
                borderRadius: BorderRadius.circular(14),
                child: Container(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFD97706).withValues(alpha: .08),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: const Color(0xFFD97706).withValues(alpha: .4),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.hourglass_top_rounded,
                        color: Color(0xFFD97706),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'On hold (referrals) ₹$onHold',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                color: Color(0xFFB45309),
                              ),
                            ),
                            Text(
                              'Comes to your Pezvo Cash when your friends order',
                              style: TextStyle(
                                fontSize: 12,
                                color: c.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(Icons.chevron_right_rounded, color: c.textHint),
                    ],
                  ),
                ),
              ),
            ],
            const SizedBox(height: 14),
            Row(
              children: [
                _Earn(
                  icon: Icons.card_giftcard_rounded,
                  title: 'Refer',
                  detail:
                      config.referralRewardRupees > 0
                          ? '₹${config.referralRewardRupees} per friend'
                          : 'Invite friends',
                  onTap: () => context.push('/referral'),
                ),
                const SizedBox(width: 8),
                _Earn(
                  icon: Icons.receipt_long_rounded,
                  title: 'Cashback',
                  detail:
                      config.cashbackPercent > 0
                          ? '${_pct(config.cashbackPercent)} on every order'
                          : 'Scratch card after delivery',
                ),
                const SizedBox(width: 8),
                _Earn(
                  icon: Icons.sports_esports_rounded,
                  title: 'Play',
                  detail: 'Games & daily check-in',
                  onTap: () => context.go('/home/rewards'),
                ),
              ],
            ),
            // Gift cards (web admin → Settings): redeem a code into Pezvo Cash.
            if (config.giftCardsEnabled) ...[
              const SizedBox(height: 14),
              const _GiftCardRedeem(),
            ],
            const SizedBox(height: 18),
            Text(
              'History',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: c.textPrimary,
              ),
            ),
            const SizedBox(height: 8),
            wallet.when(
              loading:
                  () => const Padding(
                    padding: EdgeInsets.all(32),
                    child: Center(child: CircularProgressIndicator()),
                  ),
              error: (_, __) => const SizedBox.shrink(),
              data: (w) {
                if (w == null) {
                  return _Empty(
                    text: 'Couldn’t load your Pezvo Cash. Pull to retry.',
                  );
                }
                if (w.transactions.isEmpty) {
                  return _Empty(
                    text:
                        'No Pezvo Cash yet. Cashback, referrals, scratch '
                        'cards and games add money here.',
                  );
                }
                return Container(
                  decoration: BoxDecoration(
                    color: c.surface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: c.cardBorder),
                  ),
                  child: Column(
                    children: [
                      for (var i = 0; i < w.transactions.length; i++)
                        _TxnRow(
                          txn: w.transactions[i],
                          last: i == w.transactions.length - 1,
                        ),
                    ],
                  ),
                );
              },
            ),
            const SizedBox(height: 14),
            Text(
              'Pezvo Cash can’t be withdrawn or transferred. It’s taken off '
              'your bill before you pay; you can switch it off at checkout.',
              style: TextStyle(fontSize: 12, color: c.textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}

String _pct(double p) =>
    p == p.roundToDouble()
        ? '${p.toStringAsFixed(0)}%'
        : '${p.toStringAsFixed(1)}%';

const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

String _shortDate(DateTime d) => '${d.day} ${_months[d.month - 1]}';

/// History line for a Pezvo Cash entry. The server's description is used
/// when it has one; types without one get a plain label.
String walletTxnTitle(WalletTxnModel t) {
  if (t.type == 'CoinsConverted') return 'Your coins converted';
  final d = t.description.trim();
  if (d.isNotEmpty) return d;
  final order = t.orderNumber == null ? '' : ' · ${t.orderNumber}';
  switch (t.type) {
    case 'Cashback':
      return 'Cashback$order';
    case 'GoldenHour':
      return 'Golden hour bonus$order';
    case 'Streak':
      return 'Daily check-in';
    case 'Game':
      return 'Game win';
    case 'ScratchWin':
      return 'Scratch card win';
    case 'Referral':
      return 'Referral reward';
    case 'WelcomeBonus':
      return 'Welcome money';
    case 'WelcomeExpired':
      return 'Welcome money expired';
    case 'OrderPayment':
      return 'Used on order$order';
    case 'OrderPaymentReversal':
    case 'Refund':
      return 'Refund$order';
    case 'GiftCard':
      return 'Gift card';
    case 'AdminAdjustment':
      return 'Adjustment by Pezvo';
    default:
      return 'Pezvo Cash';
  }
}

class _Earn extends StatelessWidget {
  const _Earn({
    required this.icon,
    required this.title,
    required this.detail,
    this.onTap,
  });
  final IconData icon;
  final String title, detail;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Expanded(
      child: Material(
        color: c.surface,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Container(
            constraints: const BoxConstraints(minHeight: 92),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: c.cardBorder),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, color: GoldTones.text(context), size: 22),
                const SizedBox(height: 4),
                Text(
                  title,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: c.textPrimary,
                  ),
                ),
                Text(
                  detail,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 11.5, color: c.textSecondary),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TxnRow extends StatelessWidget {
  const _TxnRow({required this.txn, required this.last});
  final WalletTxnModel txn;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final d = txn.createdAt;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        border:
            last
                ? null
                : Border(bottom: BorderSide(color: c.divider, width: .5)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  walletTxnTitle(txn),
                  style: TextStyle(fontSize: 14, color: c.textPrimary),
                ),
                Text(
                  _shortDate(d),
                  style: TextStyle(fontSize: 12, color: c.textSecondary),
                ),
              ],
            ),
          ),
          Text(
            txn.isCredit ? '+${rupees(txn.amount)}' : rupees(txn.amount),
            style: TextStyle(
              fontWeight: FontWeight.w700,
              color:
                  txn.isCredit
                      ? (dark ? const Color(0xFF4FD1A5) : AppColors.green)
                      : c.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.text});
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 8),
    child: Text(
      text,
      textAlign: TextAlign.center,
      style: TextStyle(color: context.colors.textSecondary),
    ),
  );
}

class _GiftCardRedeem extends ConsumerStatefulWidget {
  const _GiftCardRedeem();
  @override
  ConsumerState<_GiftCardRedeem> createState() => _GiftCardRedeemState();
}

class _GiftCardRedeemState extends ConsumerState<_GiftCardRedeem> {
  final _code = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _redeem() async {
    final code = _code.text.trim().toUpperCase();
    if (code.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final res = await ref
          .read(dioProvider)
          .post(
            '${ApiConstants.wallet}/gift-cards/redeem',
            data: {'code': code},
          );
      final data = (res.data as Map<String, dynamic>)['data'] as Map?;
      final amount = (data?['amount'] as num?)?.toDouble() ?? 0;
      Analytics().track('gift_card_redeemed', {'amount': amount});
      refreshEngagement(ref);
      if (!mounted) return;
      _code.clear();
      FocusScope.of(context).unfocus();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${rupees(amount)} added to your Pezvo Cash'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } on DioException catch (e) {
      final body = e.response?.data;
      setState(
        () =>
            _error =
                body is Map && body['message'] is String
                    ? body['message'] as String
                    : 'Couldn’t redeem this code. Please try again.',
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.gold.withValues(alpha: .7)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.redeem_rounded, color: GoldTones.text(context)),
              const SizedBox(width: 8),
              Text(
                'Have a gift card?',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: c.textPrimary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _code,
                  textCapitalization: TextCapitalization.characters,
                  onSubmitted: (_) => _redeem(),
                  decoration: InputDecoration(
                    hintText: 'PZGC-XXXX-XXXX',
                    isDense: true,
                    errorText: _error,
                    errorMaxLines: 2,
                    filled: true,
                    fillColor: c.background,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: c.border),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: c.border),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: _busy ? null : _redeem,
                style: goldButtonStyle(context, height: 46).copyWith(
                  minimumSize: const WidgetStatePropertyAll(Size(92, 46)),
                ),
                child: Text(_busy ? '…' : 'Redeem'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
