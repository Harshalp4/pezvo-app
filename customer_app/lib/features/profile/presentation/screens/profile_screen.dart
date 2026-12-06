import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_text_styles.dart';
import '../../../../core/providers/app_config_provider.dart';
import '../../../../features/auth/presentation/providers/auth_provider.dart';
import '../../data/profile_repository.dart';
import '../providers/profile_provider.dart';
import 'package:pezvo_app/core/theme/app_color_scheme.dart';
import 'package:pezvo_app/core/theme/theme_provider.dart';
import 'package:pezvo_app/core/widgets/loading_overlay.dart';
import 'package:pezvo_app/features/offers/presentation/providers/offer_ribbons_provider.dart'
    show offerRewardsCardSashProvider;
import 'package:pezvo_app/features/offers/presentation/widgets/corner_sash.dart';
import 'package:pezvo_app/features/offers/presentation/widgets/offer_ribbon_bar.dart';

class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  // Legal links.
  static const _privacyUrl = String.fromEnvironment('PRIVACY_URL');
  static const _termsUrl = String.fromEnvironment('TERMS_URL');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Load addresses once for the count. Guard on addressesLoaded (not on the
    // list being empty) so a user with zero addresses doesn't loop forever.
    final profileState = ref.watch(profileProvider);
    if (!profileState.addressesLoaded && !profileState.addressLoading) {
      Future.microtask(
        () => ref.read(profileProvider.notifier).loadAddresses(),
      );
    }

    final authState = ref.watch(authProvider);
    final user = authState.user;

    final config = ref.watch(appConfigProvider);
    final goldT = config.loyaltyGoldThreshold;
    final platT = config.loyaltyPlatinumThreshold;

    final initials = _getInitials(user?.name ?? user?.phone ?? '?');
    final coins = user?.coinBalance ?? 0;
    final coinRate = config.coinValueRupees; // from DB (default 0.1)
    final coinsValue = (coins * coinRate).toStringAsFixed(0);
    final isGold = coins >= goldT;
    final isPlatinum = coins >= platT;
    final tierName = isPlatinum ? 'PLATINUM' : (isGold ? 'GOLD' : 'SILVER');
    final tierColor =
        isPlatinum
            ? context.colors.primary
            : (isGold ? AppColors.amber : context.colors.textSecondary);
    final coinsToNext =
        isPlatinum ? 0 : (isGold ? platT - coins : goldT - coins);
    final nextTierName = isPlatinum ? '' : (isGold ? 'Platinum' : 'Gold');
    final tierProgress =
        isPlatinum
            ? 1.0
            : (isGold
                ? (coins - goldT) / (platT - goldT)
                : coins / goldT.toDouble());

    return Scaffold(
      backgroundColor: context.colors.background,
      appBar: AppBar(
        backgroundColor: context.colors.background,
        title: const Text('Profile', style: AppTextStyles.heading2),
        actions: [
          TextButton(
            onPressed: () => context.push('/profile/edit'),
            child: Text(
              'Edit',
              style: AppTextStyles.body.copyWith(
                color: context.colors.brandBlue,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 8),

            // ── Profile header (tap → edit) ──
            _ProfileHeaderCard(
              initials: initials,
              name: user?.name,
              email: user?.email,
              phone: user?.phone,
              photoUrl: user?.profilePhotoUrl,
              onTap: () => context.push('/profile/edit'),
            ),

            const SizedBox(height: 20),

            const OfferRibbonBar(
              screen: 'profile',
              margin: EdgeInsets.only(bottom: 12),
            ),

            // ── Coins Card ── (sash when an offer targets it)
            OfferRewardsSash(
              child: Container(
                // Extra right space so the sash never covers the tier badge.
                padding: EdgeInsets.fromLTRB(
                  16,
                  16,
                  ref.watch(offerRewardsCardSashProvider) != null ? 54 : 16,
                  16,
                ),
                decoration: BoxDecoration(
                  color: context.colors.surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: context.colors.cardBorder),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Text('🪙', style: TextStyle(fontSize: 20)),
                        const SizedBox(width: 8),
                        const Text(
                          'Pezvo Coins',
                          style: AppTextStyles.heading3,
                        ),
                        const Spacer(),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: tierColor.withOpacity(0.15),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: tierColor.withOpacity(0.4),
                              width: 0.8,
                            ),
                          ),
                          child: Text(
                            tierName,
                            style: AppTextStyles.caption.copyWith(
                              color: tierColor,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 1,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          '$coins',
                          style: TextStyle(
                            fontSize: 28,
                            fontWeight: FontWeight.bold,
                            color: context.colors.textPrimary,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Padding(
                          padding: const EdgeInsets.only(bottom: 3),
                          child: Text(
                            'coins',
                            style: AppTextStyles.body.copyWith(
                              color: context.colors.textSecondary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Padding(
                          padding: const EdgeInsets.only(bottom: 2),
                          child: Text(
                            '≈ ₹$coinsValue',
                            style: AppTextStyles.body.copyWith(
                              color: AppColors.green,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (!isPlatinum) ...[
                      const SizedBox(height: 10),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: tierProgress.clamp(0.0, 1.0),
                          backgroundColor: context.colors.border,
                          valueColor: AlwaysStoppedAnimation(tierColor),
                          minHeight: 6,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '$coinsToNext coins to $nextTierName',
                        style: AppTextStyles.caption.copyWith(
                          color: context.colors.textSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),

            const SizedBox(height: 20),

            // ── Account ──
            const _SectionHeader('ACCOUNT'),
            const SizedBox(height: 8),
            _SettingsGroup(
              children: [
                _SettingsTile(
                  icon: Icons.receipt_long_rounded,
                  iconColor: AppColors.accent,
                  label: 'My Orders',
                  onTap: () => context.push('/home/orders'),
                ),
                const _Divider(),
                _SettingsTile(
                  icon: Icons.location_on_rounded,
                  iconColor: context.colors.primary,
                  label: 'Saved addresses',
                  trailingValue:
                      '${ref.watch(profileProvider).addresses.length} saved',
                  onTap: () => context.push('/profile/addresses'),
                ),
                const _Divider(),
                _SettingsTile(
                  icon: Icons.school_rounded,
                  iconColor: AppColors.purple,
                  label: 'Student discount',
                  trailingValue:
                      (user?.isStudentVerified ?? false)
                          ? 'Verified ✓'
                          : 'Verify',
                  trailingColor:
                      (user?.isStudentVerified ?? false)
                          ? AppColors.green
                          : context.colors.primary,
                  onTap: () => context.push('/profile/student-verify'),
                ),
              ],
            ),

            const SizedBox(height: 20),

            // ── Rewards ──
            const _SectionHeader('REWARDS'),
            const SizedBox(height: 8),
            _SettingsGroup(
              children: [
                _SettingsTile(
                  icon: Icons.card_giftcard_rounded,
                  iconColor: AppColors.purple,
                  label: 'Refer & Earn',
                  onTap: () => context.push('/profile/refer'),
                ),
                const _Divider(),
                _SettingsTile(
                  icon: Icons.stars_rounded,
                  iconColor: AppColors.amber,
                  label: 'Rewards & Coins',
                  trailingValue: '\u{1FA99} $coins',
                  trailingColor: AppColors.amber,
                  onTap: () => context.push('/home/rewards'),
                ),
                const _Divider(),
                _SettingsTile(
                  icon: Icons.savings_rounded,
                  iconColor: AppColors.green,
                  label: 'Savings & Coins',
                  trailingValue: '\u{20B9}$coinsValue',
                  trailingColor: AppColors.green,
                  onTap: () => context.push('/home/savings'),
                ),
              ],
            ),

            const SizedBox(height: 20),

            // ── Appearance ──
            const _SectionHeader('APPEARANCE'),
            const SizedBox(height: 8),
            const _SettingsGroup(children: [_AppearanceTile()]),

            const SizedBox(height: 20),

            // ── Support ──
            const _SectionHeader('SUPPORT'),
            const SizedBox(height: 8),
            _SettingsGroup(
              children: [
                _SettingsTile(
                  icon: Icons.headset_mic_rounded,
                  iconColor: context.colors.primary,
                  label: 'Help & Support',
                  onTap: () => context.push('/profile/support'),
                ),
                const _Divider(),
                // Opens the OS-level notification settings for the app — the
                // actual on/off control lives there, not in-app, so we don't
                // pretend with a hardcoded "On" value. (The notification inbox
                // stays reachable from the home-screen bell.)
                _SettingsTile(
                  icon: Icons.notifications_rounded,
                  iconColor: AppColors.amber,
                  label: 'Notification settings',
                  onTap: () => openAppSettings(),
                ),
              ],
            ),

            const SizedBox(height: 20),

            // ── About ──
            const _SectionHeader('ABOUT'),
            const SizedBox(height: 8),
            _SettingsGroup(
              children: [
                _SettingsTile(
                  icon: Icons.info_rounded,
                  iconColor: AppColors.brandBlue,
                  label: 'About Pezvo',
                  onTap: () => context.push('/about'),
                ),
                const _Divider(),
                _SettingsTile(
                  icon: Icons.privacy_tip_rounded,
                  iconColor: context.colors.primary,
                  label: 'Privacy Policy',
                  onTap: () => _launchExternal(context, _privacyUrl),
                ),
                const _Divider(),
                _SettingsTile(
                  icon: Icons.description_rounded,
                  iconColor: context.colors.textSecondary,
                  label: 'Terms of Service',
                  onTap: () => _launchExternal(context, _termsUrl),
                ),
              ],
            ),

            const SizedBox(height: 20),

            // ── Danger zone ──
            _SettingsGroup(
              children: [
                _SettingsTile(
                  icon: Icons.logout_rounded,
                  iconColor: AppColors.red,
                  label: 'Logout',
                  labelColor: AppColors.red,
                  onTap: () => _confirmLogout(context, ref),
                ),
                const _Divider(),
                _SettingsTile(
                  icon: Icons.delete_forever_rounded,
                  iconColor: AppColors.red,
                  label: 'Delete account',
                  labelColor: AppColors.red,
                  onTap: () => _confirmDeleteAccount(context, ref),
                ),
              ],
            ),

            const SizedBox(height: 20),

            // ── App version ──
            const Center(child: _AppVersionLabel()),

            const SizedBox(height: 32),
          ],
        ),
      ),
    );
  }

  String _getInitials(String name) {
    final parts = name.trim().split(' ');
    if (parts.length >= 2) {
      return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
    }
    return name.isNotEmpty ? name[0].toUpperCase() : '?';
  }

  Future<void> _launchExternal(BuildContext context, String url) async {
    if (url.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'This information is not available yet. Please contact support.',
          ),
        ),
      );
      return;
    }
    final ok = await launchUrl(
      Uri.parse(url),
      mode: LaunchMode.externalApplication,
    );
    if (!ok && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not open the link.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  void _confirmLogout(BuildContext context, WidgetRef ref) {
    showDialog(
      context: context,
      builder:
          (ctx) => AlertDialog(
            backgroundColor: context.colors.surface,
            title: const Text('Logout', style: AppTextStyles.heading3),
            content: Text(
              'Are you sure you want to logout?',
              style: AppTextStyles.body.copyWith(
                color: context.colors.textSecondary,
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              TextButton(
                onPressed: () async {
                  Navigator.pop(ctx);
                  await ref.read(authProvider.notifier).logout();
                  if (context.mounted) context.go('/auth/email');
                },
                child: Text(
                  'Logout',
                  style: AppTextStyles.button.copyWith(color: AppColors.red),
                ),
              ),
            ],
          ),
    );
  }

  // ── Account deletion (App Store 5.1.1(v) + DPDP/GDPR) ──

  void _confirmDeleteAccount(BuildContext context, WidgetRef ref) {
    showDialog(
      context: context,
      builder:
          (ctx) => AlertDialog(
            backgroundColor: context.colors.surface,
            title: const Text('Delete account', style: AppTextStyles.heading3),
            content: Text(
              'This permanently deletes your account and personal data — your name, '
              'phone number, email and saved addresses. This cannot be undone, and '
              'you will be signed out. Your past order records are kept in '
              'anonymised form.\n\nAre you sure you want to delete your account?',
              style: AppTextStyles.body.copyWith(
                color: context.colors.textSecondary,
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              TextButton(
                onPressed: () async {
                  Navigator.pop(ctx);
                  await _deleteAccount(context, ref);
                },
                child: Text(
                  'Delete account',
                  style: AppTextStyles.button.copyWith(color: AppColors.red),
                ),
              ),
            ],
          ),
    );
  }

  Future<void> _deleteAccount(BuildContext context, WidgetRef ref) async {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder:
          (_) => const Center(
            child: Material(
              type: MaterialType.transparency,
              child: AppLoader(message: 'Deleting account…'),
            ),
          ),
    );

    final result = await ref.read(profileRepositoryProvider).deleteAccount();

    if (context.mounted) {
      Navigator.of(context, rootNavigator: true).pop(); // dismiss progress
    }

    if (result.success) {
      await ref.read(authProvider.notifier).logout();
      if (context.mounted) {
        context.go('/auth/email');
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Your account has been deleted.'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } else if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(result.message ?? 'Failed to delete account'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }
}

class _SettingsTile extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String label;
  final Color? labelColor;
  final String? trailingValue;
  final Color? trailingColor;
  final VoidCallback onTap;

  const _SettingsTile({
    required this.icon,
    required this.iconColor,
    required this.label,
    this.labelColor,
    this.trailingValue,
    this.trailingColor,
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
                child: Text(
                  label,
                  style: AppTextStyles.body.copyWith(
                    color: labelColor ?? context.colors.textPrimary,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              if (trailingValue != null) ...[
                Text(
                  trailingValue!,
                  style: AppTextStyles.bodySmall.copyWith(
                    color: trailingColor ?? context.colors.textSecondary,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(width: 4),
              ],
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

/// Auto / Light / Dark. Auto follows the phone's setting (the default); the
/// choice is saved and applied instantly.
class _AppearanceTile extends ConsumerWidget {
  const _AppearanceTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(themeModeProvider);
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: c.primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                alignment: Alignment.center,
                child: Icon(Icons.contrast_rounded, color: c.primary, size: 18),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Theme',
                      style: AppTextStyles.body.copyWith(
                        color: c.textPrimary,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    Text(
                      mode == ThemeMode.system
                          ? 'Matches your phone setting'
                          : mode == ThemeMode.dark
                          ? 'Always dark'
                          : 'Always light',
                      style: AppTextStyles.bodySmall.copyWith(
                        color: c.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<ThemeMode>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(
                  value: ThemeMode.system,
                  icon: Icon(Icons.brightness_auto_rounded, size: 18),
                  label: Text('Auto'),
                ),
                ButtonSegment(
                  value: ThemeMode.light,
                  icon: Icon(Icons.light_mode_rounded, size: 18),
                  label: Text('Light'),
                ),
                ButtonSegment(
                  value: ThemeMode.dark,
                  icon: Icon(Icons.dark_mode_rounded, size: 18),
                  label: Text('Dark'),
                ),
              ],
              selected: {mode},
              onSelectionChanged:
                  (s) => ref.read(themeModeProvider.notifier).setMode(s.first),
              style: SegmentedButton.styleFrom(
                minimumSize: const Size(0, 44),
                selectedBackgroundColor: c.primary,
                selectedForegroundColor: Colors.white,
                foregroundColor: c.textPrimary,
                side: BorderSide(color: c.border),
              ),
            ),
          ),
        ],
      ),
    );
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

// ─── Profile header card ─────────────────────────────────────────────────────

class _ProfileHeaderCard extends StatelessWidget {
  final String initials;
  final String? name;
  final String? email;
  final String? phone;
  final String? photoUrl;
  final VoidCallback onTap;

  const _ProfileHeaderCard({
    required this.initials,
    required this.name,
    required this.email,
    required this.phone,
    required this.photoUrl,
    required this.onTap,
  });

  String get _formattedPhone {
    final p = phone ?? '';
    if (p.isEmpty) return '';
    return p.startsWith('+') ? p : '+91$p';
  }

  @override
  Widget build(BuildContext context) {
    final displayName =
        (name != null && name!.trim().isNotEmpty) ? name! : 'Add your name';
    final subtitle =
        (email != null && email!.trim().isNotEmpty) ? email! : _formattedPhone;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: context.colors.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: context.colors.cardBorder),
          ),
          child: Row(
            children: [
              _Avatar(initials: initials, photoUrl: photoUrl),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      displayName,
                      style: AppTextStyles.heading3.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (subtitle.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        subtitle,
                        style: AppTextStyles.bodySmall.copyWith(
                          color: context.colors.textSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                Icons.edit_outlined,
                size: 18,
                color: context.colors.textHint,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Avatar extends StatelessWidget {
  final String initials;
  final String? photoUrl;

  const _Avatar({required this.initials, required this.photoUrl});

  Widget _fallback(BuildContext context) {
    return Container(
      width: 56,
      height: 56,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [context.colors.primaryDark, AppColors.purple],
        ),
      ),
      alignment: Alignment.center,
      child: Text(
        initials,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 20,
          fontWeight: FontWeight.bold,
          letterSpacing: 1,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final url = photoUrl;
    if (url == null || url.trim().isEmpty) {
      return _fallback(context);
    }
    return ClipOval(
      child: CachedNetworkImage(
        imageUrl: url,
        width: 56,
        height: 56,
        fit: BoxFit.cover,
        placeholder: (_, __) => _fallback(context),
        errorWidget: (_, __, ___) => _fallback(context),
      ),
    );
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

// ─── Settings group container ────────────────────────────────────────────────

class _SettingsGroup extends StatelessWidget {
  final List<Widget> children;
  const _SettingsGroup({required this.children});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: context.colors.cardBorder),
      ),
      child: Column(children: children),
    );
  }
}

// ─── App version label ───────────────────────────────────────────────────────

class _AppVersionLabel extends StatelessWidget {
  const _AppVersionLabel();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<PackageInfo>(
      future: PackageInfo.fromPlatform(),
      builder: (context, snapshot) {
        final info = snapshot.data;
        final label =
            info == null ? '' : 'v${info.version} (${info.buildNumber})';
        return Text(
          label,
          style: AppTextStyles.caption.copyWith(color: context.colors.textHint),
        );
      },
    );
  }
}
