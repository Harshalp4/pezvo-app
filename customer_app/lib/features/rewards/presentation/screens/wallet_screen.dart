import 'package:dio/dio.dart';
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

/// Pezvo Wallet: one rupee balance, credited only by Pezvo (scratch wins,
/// referrals, refunds, converted coins) and spent automatically at checkout.
class WalletScreen extends ConsumerWidget {
  const WalletScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final wallet = ref.watch(walletProvider);
    final summary = ref.watch(rewardsSummaryProvider).valueOrNull;
    final dark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: c.background,
      appBar: AppBar(
        backgroundColor: c.background,
        elevation: 0,
        title: Text(
          'Pezvo Wallet',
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
                      'Available balance',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: GoldTones.light,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      wallet.valueOrNull == null
                          ? '—'
                          : rupees(wallet.valueOrNull!.balance),
                      style: const TextStyle(
                        fontSize: 36,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -.5,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Used automatically at your next checkout',
                      style: TextStyle(
                        fontSize: 13,
                        color: Colors.white.withValues(alpha: .85),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                _Earn(
                  icon: Icons.card_giftcard_rounded,
                  title: 'Refer',
                  detail: 'Earn for each friend',
                  onTap: () => context.push('/profile/refer'),
                ),
                const SizedBox(width: 8),
                const _Earn(
                  icon: Icons.auto_awesome_rounded,
                  title: 'Scratch',
                  detail: 'After every delivery',
                ),
                const SizedBox(width: 8),
                _Earn(
                  icon: Icons.toll_rounded,
                  title: 'Coins',
                  detail:
                      summary == null
                          ? 'Convert to ₹'
                          : '${summary.coinBalance} coins',
                  onTap:
                      summary == null
                          ? null
                          : () =>
                              _convertSheet(context, ref, summary.coinBalance),
                ),
              ],
            ),
            // Gift cards (web admin → Settings): redeem a code into the wallet.
            if (ref.watch(appConfigProvider).giftCardsEnabled) ...[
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
                    text: 'Couldn’t load your wallet. Pull to retry.',
                  );
                }
                if (w.transactions.isEmpty) {
                  return _Empty(
                    text:
                        'No wallet activity yet. Scratch cards after each '
                        'delivery and referrals add money here.',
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
              'Wallet money can’t be withdrawn or transferred. It’s applied '
              'to your bill before you pay.',
              style: TextStyle(fontSize: 12, color: c.textSecondary),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _convertSheet(
    BuildContext context,
    WidgetRef ref,
    int coins,
  ) async {
    final rate = ref.read(appConfigProvider).coinValueRupees;
    const minimum = 100;
    final messenger = ScaffoldMessenger.of(context);
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: context.colors.surface,
      builder: (sheet) {
        final ok = coins >= minimum;
        final value = coins * rate;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Convert coins to wallet',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                Text(
                  ok
                      ? 'Move all $coins coins into your wallet as '
                          '${rupees(value)}.'
                      : 'You need at least $minimum coins to convert. You '
                          'have $coins.',
                  style: TextStyle(color: sheet.colors.textSecondary),
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed:
                      !ok
                          ? null
                          : () async {
                            Navigator.pop(sheet);
                            try {
                              await convertCoinsToWallet(ref, coins);
                              refreshEngagement(ref);
                              messenger.showSnackBar(
                                SnackBar(
                                  content: Text(
                                    '${rupees(value)} added to your wallet',
                                  ),
                                ),
                              );
                            } on DioException catch (e) {
                              final msg =
                                  (e.response?.data is Map)
                                      ? (e.response!.data['message']
                                              ?.toString() ??
                                          'Couldn’t convert coins.')
                                      : 'Couldn’t convert coins.';
                              messenger.showSnackBar(
                                SnackBar(content: Text(msg)),
                              );
                            }
                          },
                  style: goldButtonStyle(sheet),
                  child: Text(
                    ok ? 'Convert to ${rupees(value)}' : 'Not enough coins',
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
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
    const months = [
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
                  txn.description,
                  style: TextStyle(fontSize: 14, color: c.textPrimary),
                ),
                Text(
                  '${d.day} ${months[d.month - 1]}',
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
          content: Text('${rupees(amount)} added to your Pezvo Wallet'),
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
