import 'package:flutter/material.dart';
import 'package:pezvo_app/core/widgets/loading_overlay.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/providers/app_config_provider.dart';
import '../../../../core/widgets/gold.dart';
import '../../../rewards/data/engagement.dart';
import '../providers/savings_provider.dart';
import 'package:pezvo_app/core/theme/app_color_scheme.dart';

/// My savings: everything saved with Pezvo (offers, student discount,
/// Pezvo Cash used) and the Pezvo Cash balance. All in rupees.
class SavingsScreen extends ConsumerStatefulWidget {
  const SavingsScreen({super.key});

  @override
  ConsumerState<SavingsScreen> createState() => _SavingsScreenState();
}

class _SavingsScreenState extends ConsumerState<SavingsScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(savingsProvider.notifier).loadAll();
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(savingsProvider);
    final config = ref.watch(appConfigProvider);
    final s = state.savings;
    final cash = ref.watch(rewardsSummaryProvider).valueOrNull?.walletBalance;
    final c = context.colors;

    Widget row(String label, double v) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(
            child: Text(label, style: TextStyle(color: c.textSecondary)),
          ),
          Text(
            rupees(v),
            style: TextStyle(fontWeight: FontWeight.w700, color: c.textPrimary),
          ),
        ],
      ),
    );

    return Scaffold(
      backgroundColor: c.background,
      appBar: AppBar(
        backgroundColor: c.background,
        elevation: 0,
        title: Text(
          'My savings',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: c.textPrimary,
          ),
        ),
      ),
      body:
          state.isLoading && s == null
              ? const Center(child: AppLoader(message: 'Loading your savings…'))
              : RefreshIndicator(
                color: c.primary,
                onRefresh: () async {
                  refreshEngagement(ref);
                  await ref.read(savingsProvider.notifier).refresh();
                },
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                  children: [
                    Center(
                      child: Column(
                        children: [
                          const SizedBox(height: 12),
                          const GoldCoin(size: 48),
                          const SizedBox(height: 10),
                          Text(
                            s == null ? '—' : rupees(s.totalSaved),
                            style: TextStyle(
                              fontSize: 40,
                              fontWeight: FontWeight.w700,
                              color: c.textPrimary,
                              letterSpacing: -1,
                            ),
                          ),
                          Text(
                            s == null || s.orderCount == 0
                                ? 'saved with Pezvo'
                                : 'saved with Pezvo · ${s.orderCount} orders',
                            style: TextStyle(
                              fontSize: 13,
                              color: c.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 20),
                        ],
                      ),
                    ),
                    if (s != null && s.totalSaved > 0)
                      Container(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                        decoration: BoxDecoration(
                          color: c.surface,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: c.border, width: .8),
                        ),
                        child: Column(
                          children: [
                            if (s.otherSavings > 0)
                              row('Offers and Pezvo Cash used', s.otherSavings),
                            if (s.studentSavings > 0)
                              row('Student discount', s.studentSavings),
                            if (s.adminSavings > 0)
                              row('Special discounts', s.adminSavings),
                            if (s.coinSavings > 0)
                              row('Coins used (old orders)', s.coinSavings),
                          ],
                        ),
                      ),
                    const SizedBox(height: 14),
                    PremiumCard(
                      onTap: () => context.push('/wallet'),
                      padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Pezvo Cash',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: GoldTones.light,
                                  ),
                                ),
                                Text(
                                  cash == null ? '—' : rupees(cash),
                                  style: const TextStyle(
                                    fontSize: 26,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Text(
                                  config.cashbackPercent > 0
                                      ? '${config.cashbackPercent.toStringAsFixed(config.cashbackPercent % 1 == 0 ? 0 : 1)}% cashback on every order'
                                      : 'Rewards come here as rupees',
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    color: premiumSoft,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Icon(Icons.chevron_right_rounded),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    ListTile(
                      onTap: () => context.push('/referral'),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(
                          color: c.primary.withValues(alpha: .2),
                        ),
                      ),
                      tileColor: c.primary.withValues(alpha: .06),
                      leading: const Text(
                        '\u{1F381}',
                        style: TextStyle(fontSize: 22),
                      ),
                      title: Text(
                        config.referralRewardRupees > 0
                            ? 'Refer friends & get ₹${config.referralRewardRupees} each'
                            : 'Refer friends',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: c.primary,
                        ),
                      ),
                      trailing: Icon(
                        Icons.arrow_forward_ios_rounded,
                        size: 14,
                        color: c.primary,
                      ),
                    ),
                  ],
                ),
              ),
    );
  }
}
