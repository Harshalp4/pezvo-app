import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/config/app_version.dart';
import '../../../../core/constants/app_colors.dart';
import '../providers/auth_provider.dart';
import '../widgets/alarm_sound_card.dart';
import '../widgets/test_alarm_card.dart';

class AccountScreen extends ConsumerWidget {
  const AccountScreen({super.key, this.focusAlarm = false});

  /// Opened from the daily "Check today's alarm" card: scroll to Test alarm.
  final bool focusAlarm;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authProvider);

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        title: Text(
          'Account',
          style: TextStyle(
            color: AppColors.textPrimary,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Profile card
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              children: [
                CircleAvatar(
                  radius: 36,
                  backgroundColor: AppColors.primary.withValues(alpha: 0.2),
                  child: Text(
                    _initials(auth.userName ?? ''),
                    style: const TextStyle(
                      color: AppColors.primary,
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  auth.userName ?? 'User',
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: _roleColor(auth.role).withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    _roleLabel(auth.role),
                    style: TextStyle(
                      color: _roleColor(auth.role),
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Info items
          if (auth.email != null && auth.email!.isNotEmpty)
            _buildInfoTile(Icons.email_outlined, 'Email', auth.email!),
          if (auth.phone != null && auth.phone!.isNotEmpty)
            _buildInfoTile(
              Icons.phone_outlined,
              'Phone',
              _formatPhone(auth.phone!),
            ),
          _buildInfoTile(Icons.work_outline, 'Role', _roleLabel(auth.role)),
          // All-access (super admin) login: jump between every work area.
          if (auth.isOperator) ...[
            const SizedBox(height: 8),
            const _WorkAreaSwitcher(),
          ],

          // Admin section (visible for Admin role)
          if (auth.isAdmin) ...[
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Admin Tools',
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 10),
                  _AdminMenuItem(
                    icon: Icons.location_on_outlined,
                    label: 'Service Zones',
                    subtitle: 'Manage serviceable pincodes',
                    onTap: () => context.push('/admin/zones'),
                  ),
                ],
              ),
            ),
          ],

          const SizedBox(height: 24),

          // Garment tag printer (per phone).
          if (auth.isFacilityStaff || auth.isOperator || auth.isAdmin) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.border),
              ),
              child: _AdminMenuItem(
                icon: Icons.print_outlined,
                label: 'Label printer',
                subtitle: 'Printer and label size for garment tags',
                onTap: () => context.push('/facility/printer'),
              ),
            ),
            const SizedBox(height: 12),
          ],

          // Change password (phone + password sign-in)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.border),
            ),
            child: _AdminMenuItem(
              icon: Icons.lock_outline,
              label: 'Change password',
              subtitle: 'For signing in with your phone number',
              onTap: () => context.push('/change-password'),
            ),
          ),

          const SizedBox(height: 24),

          // Check that new job alerts really ring on this device.
          _ScrollIntoView(enabled: focusAlarm, child: const TestAlarmCard()),

          const SizedBox(height: 16),

          // Quiet hours + "Silence for 1 hour" for this phone.
          const AlarmSoundCard(),

          const SizedBox(height: 24),

          // App info
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'App Info',
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Pezvo Operations',
                      style: TextStyle(color: AppColors.textPrimary),
                    ),
                    Text(
                      ref.watch(appVersionProvider).value ?? '',
                      style: TextStyle(color: AppColors.textSecondary),
                    ),
                  ],
                ),
              ],
            ),
          ),

          const SizedBox(height: 24),

          // Logout button
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () async {
                await ref.read(authProvider.notifier).logout();
                if (context.mounted) context.go('/login');
              },
              icon: const Icon(Icons.logout, size: 18),
              label: const Text('Logout'),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.red,
                side: const BorderSide(color: AppColors.red),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInfoTile(IconData icon, String label, String value) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          Icon(icon, color: AppColors.textSecondary, size: 20),
          const SizedBox(width: 12),
          Text(
            label,
            style: TextStyle(color: AppColors.textSecondary, fontSize: 14),
          ),
          const Spacer(),
          Flexible(
            child: Text(
              value,
              style: TextStyle(
                color: AppColors.textPrimary,
                fontSize: 14,
                fontWeight: FontWeight.w500,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  String _initials(String name) {
    if (name.isEmpty) return '?';
    final parts = name.trim().split(' ');
    if (parts.length >= 2) {
      return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
    }
    return parts[0][0].toUpperCase();
  }

  Color _roleColor(String? role) {
    switch (role) {
      case 'Rider':
        return AppColors.primary;
      case 'FacilityStaff':
        return AppColors.green;
      case 'Operator':
        return AppColors.purple;
      case 'Admin':
        return AppColors.purple;
      default:
        return AppColors.textSecondary;
    }
  }

  String _roleLabel(String? role) {
    switch (role) {
      case 'Rider':
        return 'Rider';
      case 'FacilityStaff':
        return 'Shop staff';
      case 'Operator':
        return 'All access';
      case 'Admin':
        return 'Admin';
      default:
        return role ?? 'Unknown';
    }
  }

  String _formatPhone(String phone) {
    final digits = phone.replaceAll(RegExp(r'\D'), '');
    final localNumber = digits.startsWith('91') && digits.length == 12
        ? digits.substring(2)
        : digits;
    return localNumber.length == 10 ? '+91 $localNumber' : phone;
  }
}

class _AdminMenuItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final String subtitle;
  final VoidCallback onTap;

  const _AdminMenuItem({
    required this.icon,
    required this.label,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: AppColors.primary, size: 20),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right, color: AppColors.textSecondary, size: 20),
          ],
        ),
      ),
    );
  }
}

/// Shown only to the all-access (Operator) login. One tap opens any work
/// area: the operator desk (whole order flow), the shop console, or the
/// rider job list. The router already lets this role into all of them.
class _WorkAreaSwitcher extends StatelessWidget {
  const _WorkAreaSwitcher();

  @override
  Widget build(BuildContext context) {
    final here = GoRouterState.of(context).uri.path;
    Widget tile(
      IconData icon,
      String title,
      String subtitle,
      String path,
      String area,
    ) {
      final current = here.startsWith(area);
      return Material(
        color: current
            ? AppColors.primary.withValues(alpha: 0.08)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: current ? null : () => context.go(path),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(icon, color: AppColors.primary, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
                if (current)
                  Text(
                    'Open',
                    style: TextStyle(
                      color: AppColors.primary,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  )
                else
                  Icon(Icons.chevron_right, color: AppColors.textHint),
              ],
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(8, 14, 8, 8),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Text(
              'Switch work area',
              style: TextStyle(
                color: AppColors.textSecondary,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(height: 6),
          tile(
            Icons.dashboard_outlined,
            'Operator desk',
            'Every order, start to finish',
            '/operator/dashboard',
            '/operator',
          ),
          tile(
            Icons.storefront_outlined,
            'Shop console',
            'Incoming, washing, ready, drop-offs',
            '/facility/dashboard',
            '/facility',
          ),
          tile(
            Icons.two_wheeler_outlined,
            'Rider jobs',
            'Pickups and deliveries',
            '/rider/dashboard',
            '/rider',
          ),
        ],
      ),
    );
  }
}

/// Scrolls its child into view once after the first frame (when enabled).
class _ScrollIntoView extends StatefulWidget {
  const _ScrollIntoView({required this.enabled, required this.child});
  final bool enabled;
  final Widget child;

  @override
  State<_ScrollIntoView> createState() => _ScrollIntoViewState();
}

class _ScrollIntoViewState extends State<_ScrollIntoView> {
  final _key = GlobalKey();

  @override
  void initState() {
    super.initState();
    if (widget.enabled) _scroll();
  }

  @override
  void didUpdateWidget(covariant _ScrollIntoView old) {
    super.didUpdateWidget(old);
    // The Account tab may already be open (kept alive by the bottom nav).
    if (widget.enabled && !old.enabled) _scroll();
  }

  void _scroll() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _key.currentContext;
      if (ctx != null) {
        Scrollable.ensureVisible(ctx, duration: const Duration(milliseconds: 350), alignment: 0.05);
      }
    });
  }

  @override
  Widget build(BuildContext context) => KeyedSubtree(key: _key, child: widget.child);
}
