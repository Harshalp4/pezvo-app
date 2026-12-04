import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:pezvo_app/core/constants/app_colors.dart';
import 'package:pezvo_app/core/providers/app_config_provider.dart';

/// The store-listing URL for the current platform, or null when none is
/// configured (e.g. the app isn't published on this platform's store yet).
Uri? storeUriFor(AppConfigState config) {
  // The web app updates itself on reload; there's no store to send it to.
  if (kIsWeb) return null;
  if (defaultTargetPlatform == TargetPlatform.iOS) {
    final id = config.iosAppStoreId.trim();
    return id.isEmpty ? null : Uri.parse('https://apps.apple.com/app/id$id');
  }
  if (defaultTargetPlatform == TargetPlatform.android) {
    final pkg = config.androidPackageName.trim();
    return pkg.isEmpty
        ? null
        : Uri.parse('https://play.google.com/store/apps/details?id=$pkg');
  }
  return null;
}

/// Opens the store listing for the current platform. Shared by the hard gate
/// and the soft prompt. Returns false when there was nowhere to send the user
/// (no store URL configured, or the launch failed) so the caller can show
/// feedback instead of a dead button.
Future<bool> openAppStore(WidgetRef ref) async {
  final uri = storeUriFor(ref.read(appConfigProvider));
  if (uri == null) return false;
  if (!await canLaunchUrl(uri)) return false;
  return launchUrl(uri, mode: LaunchMode.externalApplication);
}

/// True when a newer (recommended) build exists but the install is NOT below
/// the hard minimum — i.e. show a dismissible nudge, not a block. Fails closed
/// (no nudge) in every uncertain case.
final softUpdateAvailableProvider = Provider<bool>((ref) {
  final config = ref.watch(appConfigProvider);
  final recommended = config.recommendedBuild;
  final minBuild = config.minSupportedBuild;
  if (recommended <= 0) return false;
  final current = ref
      .watch(currentBuildProvider)
      .maybeWhen(data: (v) => v, orElse: () => 0);
  if (current <= 0) return false;
  // Below the hard minimum → the force gate handles it, not the soft nudge.
  if (minBuild > 0 && current < minBuild) return false;
  return current < recommended;
});

/// Shows the "Update available" bottom sheet at most once per recommended
/// build (remembered in prefs so we don't nag on every launch).
Future<void> maybeShowSoftUpdate(BuildContext context, WidgetRef ref) async {
  if (!ref.read(softUpdateAvailableProvider)) return;
  final recommended = ref.read(appConfigProvider).recommendedBuild;
  final prefs = await SharedPreferences.getInstance();
  final key = 'soft_update_dismissed_$recommended';
  if (prefs.getBool(key) == true) return;
  if (!context.mounted) return;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => const _SoftUpdateSheet(),
  );
  await prefs.setBool(key, true);
}

/// The running app's build number (CFBundleVersion / versionCode), parsed to
/// an int. Falls back to 0 if it can't be read — which makes the gate fail
/// OPEN (never locks a user out because of a read error).
final currentBuildProvider = FutureProvider<int>((ref) async {
  try {
    final info = await PackageInfo.fromPlatform();
    return int.tryParse(info.buildNumber) ?? 0;
  } catch (_) {
    return 0;
  }
});

/// True only when a forced update is required: the installed build is below
/// the admin-set `min_supported_build`. Fails open in every uncertain case
/// (config not loaded, build unknown, gate disabled with 0).
final forceUpdateRequiredProvider = Provider<bool>((ref) {
  final config = ref.watch(appConfigProvider);
  final minBuild = config.minSupportedBuild;
  if (minBuild <= 0) return false; // gate disabled
  final currentBuild = ref
      .watch(currentBuildProvider)
      .maybeWhen(data: (v) => v, orElse: () => 0);
  if (currentBuild <= 0) return false; // unknown build → don't block
  if (currentBuild >= minBuild) return false; // up to date
  // We're below the minimum — but only hard-block if there's actually a store
  // to send the user to. Forcing an update with no update path (e.g. the app
  // isn't on this platform's store yet) would brick the app behind a dead
  // button. In that case, fail OPEN rather than trap the user.
  if (storeUriFor(config) == null) return false;
  return true;
});

/// Full-screen, non-dismissible "update required" screen. Shown as an overlay
/// above the whole app when [forceUpdateRequiredProvider] is true.
class UpdateRequiredScreen extends ConsumerWidget {
  const UpdateRequiredScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Block the system back button so the gate can't be dismissed.
    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: AppColors.background,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Icon(
                  Icons.system_update_rounded,
                  size: 72,
                  color: AppColors.primary,
                ),
                const SizedBox(height: 24),
                Text(
                  'Update required',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'A newer version of Pezvo is required to continue. '
                  'Please update to the latest version to keep using the app.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.5,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 32),
                ElevatedButton(
                  onPressed: () async {
                    final ok = await openAppStore(ref);
                    if (!ok && context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Update link isn’t available yet. Please update from '
                            'the App Store / Play Store, or contact support.',
                          ),
                        ),
                      );
                    }
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: const Text(
                    'Update now',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Dismissible "Update available" bottom sheet (the soft nudge).
class _SoftUpdateSheet extends ConsumerWidget {
  const _SoftUpdateSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
      ),
      padding: EdgeInsets.fromLTRB(
        24,
        14,
        24,
        24 + MediaQuery.of(context).padding.bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: AppColors.textHint,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              Icon(
                Icons.rocket_launch_rounded,
                color: AppColors.primary,
                size: 26,
              ),
              const SizedBox(width: 10),
              Text(
                'Update available',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'A newer version of Pezvo is available with the latest features and '
            'improvements. Update now for the best experience.',
            style: TextStyle(
              fontSize: 13.5,
              height: 1.5,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 22),
          ElevatedButton(
            onPressed: () {
              openAppStore(ref);
              Navigator.of(context).pop();
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 15),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            child: const Text(
              'Update now',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
          ),
          const SizedBox(height: 6),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(
              'Maybe later',
              style: TextStyle(
                color: AppColors.textSecondary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
