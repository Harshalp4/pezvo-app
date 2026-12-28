import 'package:flutter/material.dart';
import 'package:pezvo_operations/core/constants/app_colors.dart';

/// "Sending: Dry Clean · Home Linen" — the services the customer said they
/// are handing over (parsed from the first line of specialInstructions).
class SendingServicesCard extends StatelessWidget {
  final List<String> services;

  const SendingServicesCard({super.key, required this.services});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: AppColors.primary.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.25)),
      ),
      padding: const EdgeInsets.all(14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.local_laundry_service_outlined,
              color: AppColors.primary, size: 20),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Sending',
                  style: TextStyle(
                    color: AppColors.primary,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: services
                      .map(
                        (s) => Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(
                            color: AppColors.primary.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            s,
                            style: TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      )
                      .toList(),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// "Golden hour pickup" (+N for old orders that still carry coins).
class GoldenHourBadge extends StatelessWidget {
  final int coins;

  const GoldenHourBadge({super.key, required this.coins});

  static const _gold = Color(0xFFB7791F);

  @override
  Widget build(BuildContext context) {
    final label = coins > 0
        ? 'Golden hour pickup · +$coins coins for customer'
        : 'Golden hour pickup';
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFF6C344).withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _gold.withValues(alpha: 0.45)),
      ),
      child: Row(
        children: [
          const Icon(Icons.wb_sunny_rounded, color: _gold, size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              label,
              style: const TextStyle(
                color: _gold,
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// "Pezvo Cash used −₹X" row for bill / collection screens.
class WalletPaidRow extends StatelessWidget {
  final double amount;

  const WalletPaidRow({super.key, required this.amount});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        const Icon(Icons.account_balance_wallet_rounded,
            color: AppColors.green, size: 16),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            'Pezvo Cash used',
            style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
          ),
        ),
        Text(
          '−₹${formatRupees(amount)}',
          style: const TextStyle(
            color: AppColors.green,
            fontSize: 13,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}

/// ₹ amount without trailing ".00" (e.g. 120 → "120", 99.5 → "99.50").
String formatRupees(double v) =>
    v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);
