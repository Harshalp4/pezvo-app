import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_text_styles.dart';
import '../../../../core/providers/app_config_provider.dart';
import 'package:pezvo_app/core/theme/app_color_scheme.dart';

/// Help & Support — contact channels + FAQ.
///
/// Contacts come from the remote app config (/api/config), so ops can update
/// the support phone/email from admin without an app rebuild.
class HelpSupportScreen extends ConsumerWidget {
  const HelpSupportScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watch(appConfigProvider);
    final phone = config.contactPhone;
    final email = config.contactEmail;
    return Scaffold(
      backgroundColor: context.colors.background,
      appBar: AppBar(
        backgroundColor: context.colors.background,
        title: const Text('Help & Support', style: AppTextStyles.heading2),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 12),
            const _SectionHeader('GET IN TOUCH'),
            const SizedBox(height: 8),

            if (phone.isEmpty && email.isEmpty)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text(
                  'Contact details are not available yet. Please try again later.',
                ),
              ),
            // ── Contact rows ──
            Container(
              decoration: BoxDecoration(
                color: context.colors.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: context.colors.cardBorder),
              ),
              child: Column(
                children: [
                  if (phone.isNotEmpty)
                    _ContactTile(
                      icon: Icons.chat_rounded,
                      iconColor: AppColors.green,
                      label: 'Chat on WhatsApp',
                      subtitle: 'Fastest way to reach us',
                      onTap:
                          () => _launch(
                            context,
                            Uri.parse(
                              'https://wa.me/${phone.replaceAll(RegExp(r'[^0-9]'), '')}',
                            ),
                          ),
                    ),
                  const _Divider(),
                  if (phone.isNotEmpty)
                    _ContactTile(
                      icon: Icons.call_rounded,
                      iconColor: context.colors.primary,
                      label: 'Call us',
                      subtitle: phone,
                      onTap:
                          () =>
                              _launch(context, Uri(scheme: 'tel', path: phone)),
                    ),
                  const _Divider(),
                  if (email.isNotEmpty)
                    _ContactTile(
                      icon: Icons.mail_rounded,
                      iconColor: AppColors.accent,
                      label: 'Email us',
                      subtitle: email,
                      onTap:
                          () => _launch(
                            context,
                            Uri(scheme: 'mailto', path: email),
                          ),
                    ),
                ],
              ),
            ),

            const SizedBox(height: 24),
            const _SectionHeader('FREQUENTLY ASKED'),
            const SizedBox(height: 8),

            // ── FAQ ──
            Container(
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: context.colors.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: context.colors.cardBorder),
              ),
              child: Theme(
                data: Theme.of(
                  context,
                ).copyWith(dividerColor: Colors.transparent),
                child: Column(
                  children: [
                    // Hours and turnaround come from admin config.
                    _FaqTile(
                      question: 'When will my laundry be picked up?',
                      answer:
                          'Pickups run daily within your chosen slot. Our '
                          'operating hours are ${_clock(config.operatingStart)} '
                          'to ${_clock(config.operatingEnd)}. '
                          'You will get a notification when your rider is on '
                          'the way.',
                    ),
                    const _FaqDivider(),
                    _FaqTile(
                      question: 'How long does an order take?',
                      answer:
                          'Standard orders come back in about '
                          '${config.deliveryHoursStandard} hours. Specialty '
                          'items take up to ${config.deliveryHoursSpecialty} '
                          'hours, and Express returns your order within '
                          '${config.deliveryHoursExpress} hours'
                          '${config.expressChargePercent > 0 ? ' for ${config.expressPriceLabel} on the bill' : ' at no extra charge'}.',
                    ),
                    const _FaqDivider(),
                    const _FaqTile(
                      question: 'How is pricing calculated?',
                      answer:
                          'Pricing is per item or per kg depending on the '
                          'service. You can see the full price breakdown on the '
                          'order summary before you confirm — no hidden fees.',
                    ),
                    const _FaqDivider(),
                    const _FaqTile(
                      question: 'Can I cancel or reschedule an order?',
                      answer:
                          'Yes. You can cancel or reschedule any time before '
                          'the pickup is completed, straight from the order '
                          'screen. Once items are collected, contact support '
                          'and we will help.',
                    ),
                    const _FaqDivider(),
                    const _FaqTile(
                      question: 'What if an item is damaged or missing?',
                      answer:
                          'We handle every garment with care, but if something '
                          'is damaged or missing, reach out within 48 hours of '
                          'delivery with your order details and we will make it '
                          'right.',
                    ),
                    const _FaqDivider(),
                    const _FaqTile(
                      question: 'How does Pezvo Cash work?',
                      answer:
                          'Every reward is rupees in your Pezvo Cash: '
                          'cashback after delivery, referrals, scratch cards, '
                          'games and daily check-ins. It is used on your next '
                          'order (up to the per-order limit) and can be '
                          'switched off at checkout. Open Rewards to see your '
                          'balance.',
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 32),
          ],
        ),
      ),
    );
  }

  /// "08:00" → "8:00 AM".
  static String _clock(String hhmm) {
    final p = hhmm.split(':');
    final h = int.tryParse(p.first) ?? 0;
    final m = p.length > 1 ? p[1].padLeft(2, '0') : '00';
    final h12 = h % 12 == 0 ? 12 : h % 12;
    return '$h12:$m ${h < 12 ? 'AM' : 'PM'}';
  }

  Future<void> _launch(BuildContext context, Uri uri) async {
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not open. Please try again.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }
}

// ─── Section header ──────────────────────────────────────────────────────────

class _SectionHeader extends StatelessWidget {
  final String text;
  const _SectionHeader(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Text(
        text,
        style: AppTextStyles.caption.copyWith(
          color: context.colors.textHint,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.6,
        ),
      ),
    );
  }
}

// ─── Contact tile ────────────────────────────────────────────────────────────

class _ContactTile extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String label;
  final String subtitle;
  final VoidCallback onTap;

  const _ContactTile({
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: iconColor.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                alignment: Alignment.center,
                child: Icon(icon, color: iconColor, size: 18),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: AppTextStyles.body.copyWith(
                        color: context.colors.textPrimary,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: AppTextStyles.bodySmall.copyWith(
                        color: context.colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                color: context.colors.textHint,
                size: 18,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ─── FAQ tile ────────────────────────────────────────────────────────────────

class _FaqTile extends StatelessWidget {
  final String question;
  final String answer;

  const _FaqTile({required this.question, required this.answer});

  @override
  Widget build(BuildContext context) {
    return ExpansionTile(
      tilePadding: const EdgeInsets.symmetric(horizontal: 16),
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      iconColor: context.colors.primary,
      collapsedIconColor: context.colors.textHint,
      title: Text(
        question,
        style: AppTextStyles.body.copyWith(
          color: context.colors.textPrimary,
          fontWeight: FontWeight.w500,
        ),
      ),
      children: [
        Text(
          answer,
          style: AppTextStyles.bodySmall.copyWith(
            color: context.colors.textSecondary,
            height: 1.5,
          ),
        ),
      ],
    );
  }
}

class _FaqDivider extends StatelessWidget {
  const _FaqDivider();

  @override
  Widget build(BuildContext context) {
    return Container(height: 0.5, color: context.colors.divider);
  }
}

class _Divider extends StatelessWidget {
  const _Divider();

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 0.5,
      margin: const EdgeInsets.only(left: 66),
      color: context.colors.divider,
    );
  }
}
