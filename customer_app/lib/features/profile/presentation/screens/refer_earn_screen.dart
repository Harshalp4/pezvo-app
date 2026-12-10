import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';
import '../../../../core/constants/app_text_styles.dart';
import '../../../../features/auth/presentation/providers/auth_provider.dart';
import 'package:pezvo_app/core/theme/app_color_scheme.dart';
import 'package:pezvo_app/core/constants/app_colors.dart';

/// Refer & Earn — shows the signed-in user's referral code with Copy + Share.
class ReferEarnScreen extends ConsumerWidget {
  const ReferEarnScreen({super.key});

  // Store links used in the share message.
  static const _playStoreUrl =
      'https://play.google.com/store/apps/details?id=com.pezvo.customer';
  static const _appStoreUrl = 'https://apps.apple.com/app/id6780192938';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserProvider);
    final code = user?.referralCode ?? '';
    final hasCode = code.isNotEmpty;

    return Scaffold(
      backgroundColor: context.colors.background,
      appBar: AppBar(
        backgroundColor: context.colors.background,
        title: const Text('Refer & Earn', style: AppTextStyles.heading2),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 8),

            // ── Hero ──
            Center(
              child: Column(
                children: [
                  const Text('\u{1F381}', style: TextStyle(fontSize: 44)),
                  const SizedBox(height: 12),
                  Text(
                    'Invite friends to Pezvo',
                    style: AppTextStyles.heading2.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Share your code. Your friend gets a welcome bonus, '
                    'and you earn Pezvo Coins when their first order is delivered.',
                    textAlign: TextAlign.center,
                    style: AppTextStyles.body.copyWith(
                      color: context.colors.textSecondary,
                      height: 1.5,
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 24),

            // ── Referral code box ──
            Container(
              padding: const EdgeInsets.symmetric(vertical: 22, horizontal: 16),
              decoration: BoxDecoration(
                color: context.colors.primary.withOpacity(0.06),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: context.colors.primary.withOpacity(0.35),
                  width: 1,
                ),
              ),
              child: Column(
                children: [
                  Text(
                    'YOUR REFERRAL CODE',
                    style: AppTextStyles.caption.copyWith(
                      color: context.colors.textSecondary,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.8,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    hasCode ? code : 'Not available yet',
                    style: TextStyle(
                      fontSize: hasCode ? 28 : 16,
                      fontWeight: FontWeight.w700,
                      color:
                          hasCode
                              ? context.colors.primary
                              : context.colors.textSecondary,
                      letterSpacing: hasCode ? 3 : 0,
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 16),

            // ── Copy + Share actions ──
            Row(
              children: [
                Expanded(
                  child: _OutlinedAction(
                    icon: Icons.copy_rounded,
                    label: 'Copy',
                    onTap: hasCode ? () => _copyCode(context, code) : null,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _FilledAction(
                    icon: Icons.share_rounded,
                    label: 'Share',
                    onTap: hasCode ? () => _shareCode(code) : null,
                  ),
                ),
              ],
            ),

            const SizedBox(height: 24),

            // ── How it works ──
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: context.colors.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: context.colors.cardBorder),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: const [
                  _HowStep(
                    number: '1',
                    text: 'Share your code with friends and family.',
                  ),
                  SizedBox(height: 14),
                  _HowStep(
                    number: '2',
                    text:
                        'They enter it when they sign up and get their first order delivered.',
                  ),
                  SizedBox(height: 14),
                  _HowStep(
                    number: '3',
                    text: 'You both earn Pezvo Coins to spend on laundry.',
                  ),
                ],
              ),
            ),

            const SizedBox(height: 32),
          ],
        ),
      ),
    );
  }

  void _copyCode(BuildContext context, String code) {
    Clipboard.setData(ClipboardData(text: code));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Referral code copied!'),
        behavior: SnackBarBehavior.floating,
        duration: Duration(seconds: 2),
      ),
    );
  }

  void _shareCode(String code) {
    final text =
        'Hey! I use Pezvo for laundry pickup & delivery \u{1F455}✨\n\n'
        'Use my code $code when you sign up and we both earn rewards on your first order.\n\n'
        'Get the app:\n'
        'Android: $_playStoreUrl\n'
        'iPhone: $_appStoreUrl';
    Share.share(text);
  }
}

// ─── How-it-works step ───────────────────────────────────────────────────────

class _HowStep extends StatelessWidget {
  final String number;
  final String text;

  const _HowStep({required this.number, required this.text});

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 26,
          height: 26,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: context.colors.primary.withOpacity(0.12),
          ),
          alignment: Alignment.center,
          child: Text(
            number,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: context.colors.primary,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Text(
              text,
              style: AppTextStyles.body.copyWith(
                color: context.colors.textPrimary,
                height: 1.4,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// ─── Action buttons ──────────────────────────────────────────────────────────

class _OutlinedAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  const _OutlinedAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: enabled ? context.colors.primary : context.colors.border,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 18,
                color:
                    enabled ? context.colors.primary : context.colors.textHint,
              ),
              const SizedBox(width: 8),
              Text(
                label,
                style: AppTextStyles.button.copyWith(
                  color:
                      enabled
                          ? context.colors.primary
                          : context.colors.textHint,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FilledAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  const _FilledAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            gradient:
                enabled
                    ? LinearGradient(
                      colors: [AppColors.brandBlue, AppColors.brandBlueDark],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    )
                    : null,
            color: enabled ? null : context.colors.border,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 18,
                color: enabled ? Colors.white : context.colors.textHint,
              ),
              const SizedBox(width: 8),
              Text(
                label,
                style: AppTextStyles.button.copyWith(
                  color: enabled ? Colors.white : context.colors.textHint,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
