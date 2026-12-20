import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:pezvo_operations/core/constants/app_colors.dart';
import 'package:pezvo_operations/core/network/dio_client.dart';
import 'package:pezvo_operations/core/services/alarm_quiet_hours.dart';

/// Remote app config (public /api/config). Ops-specific update keys:
///   ops_min_supported_build   — hard-block below this build (0 = off)
///   ops_recommended_build     — soft nudge below this build (0 = off)
///   ops_android_package_name  — Play listing id for the Update button
///   ops_ios_app_store_id      — App Store numeric id (if distributed on iOS)
///   ops_apk_url               — direct download link for the ops APK; when
///                               set, the Download button opens it instead of
///                               the store
/// Re-read on every resume (see [opsUpdateResumeProvider]), so raising the
/// minimum reaches phones that stay open all day. Never blocks when the check
/// fails (offline, server down, unreadable build).
/// Kept separate from the customer app's keys because the two apps version
/// independently (customer builds are ~27+, ops builds are ~5).
final opsConfigProvider = FutureProvider<Map<String, String>>((ref) async {
  try {
    final dio = ref.watch(dioProvider);
    final res = await dio.get('/api/config');
    final body = res.data;
    if (body is Map && body['data'] is Map) {
      final cfg = (body['data'] as Map).map((k, v) => MapEntry('$k', v?.toString() ?? ''));
      // Keep the shop's alarm quiet hours on the phone for the closed-app alarm.
      await AlarmQuietStore.cacheShopConfig(cfg);
      return cfg;
    }
  } catch (_) {}
  return {};
});

/// The running build number, or 0 if unreadable (gate fails OPEN).
final _currentBuildProvider = FutureProvider<int>((ref) async {
  try {
    final info = await PackageInfo.fromPlatform();
    return int.tryParse(info.buildNumber) ?? 0;
  } catch (_) {
    return 0;
  }
});

int _cfgInt(Map<String, String> cfg, String key) => int.tryParse((cfg[key] ?? '').trim()) ?? 0;

/// Oldest allowed ops build from config (0 = off). Accepts the older
/// `ops_min_build` name too and uses the higher of the two.
int opsMinBuild(Map<String, String> cfg) {
  final a = _cfgInt(cfg, 'ops_min_supported_build');
  final b = _cfgInt(cfg, 'ops_min_build');
  return a > b ? a : b;
}

/// Pure rule: block only when both numbers are known and the app is older.
/// Unknown build (0) or no minimum (0) never blocks.
bool needsForceUpdate({required int currentBuild, required int minBuild}) =>
    currentBuild > 0 && minBuild > 0 && currentBuild < minBuild;

/// Config keeps its last good value while it reloads on resume, so the block
/// screen doesn't flicker; an error/offline result is {} (never blocks).
Map<String, String> _cfgNow(Ref ref) =>
    ref.watch(opsConfigProvider).valueOrNull ?? const <String, String>{};

/// Re-fetch the remote config every time the app comes back to the front.
/// Watch it once from the app root.
final opsUpdateResumeProvider = Provider<void>((ref) {
  final listener = AppLifecycleListener(onResume: () => ref.invalidate(opsConfigProvider));
  ref.onDispose(listener.dispose);
});

/// The minimum build the server asks for (0 = off).
final opsMinBuildProvider = Provider<int>((ref) => opsMinBuild(_cfgNow(ref)));

/// True when the installed build is below the minimum → hard block.
final opsForceUpdateProvider = Provider<bool>((ref) {
  final minBuild = ref.watch(opsMinBuildProvider);
  if (minBuild <= 0) return false;
  final current = ref.watch(_currentBuildProvider).maybeWhen(data: (v) => v, orElse: () => 0);
  return needsForceUpdate(currentBuild: current, minBuild: minBuild);
});

/// True when at/above the minimum but below ops_recommended_build → soft nudge.
final opsSoftUpdateProvider = Provider<bool>((ref) {
  final cfg = _cfgNow(ref);
  final recommended = _cfgInt(cfg, 'ops_recommended_build');
  final minBuild = opsMinBuild(cfg);
  if (recommended <= 0) return false;
  final current = ref.watch(_currentBuildProvider).maybeWhen(data: (v) => v, orElse: () => 0);
  if (current <= 0) return false;
  if (minBuild > 0 && current < minBuild) return false;
  return current < recommended;
});

Future<void> _openStore(WidgetRef ref) async {
  final cfg = ref.read(opsConfigProvider).valueOrNull ?? const <String, String>{};
  Uri? uri;
  final apk = (cfg['ops_apk_url'] ?? '').trim();
  if (apk.isNotEmpty && Uri.tryParse(apk)?.hasScheme == true) {
    uri = Uri.parse(apk);
  } else if (Platform.isIOS) {
    final id = (cfg['ops_ios_app_store_id'] ?? '').trim();
    if (id.isNotEmpty) uri = Uri.parse('https://apps.apple.com/app/id$id');
  } else if (Platform.isAndroid) {
    final pkg = (cfg['ops_android_package_name'] ?? 'in.pezvo.pezvo_operations').trim();
    if (pkg.isNotEmpty) uri = Uri.parse('https://play.google.com/store/apps/details?id=$pkg');
  }
  if (uri == null) return;
  try {
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {}
}

/// Body text of the Update required screen.
String opsUpdateRequiredText(int minBuild) => minBuild > 0
    ? "This version can't do the latest checks. Ask your manager for version $minBuild (or newer)."
    : "This version can't do the latest checks. Ask your manager for the new version.";

/// Show the soft "Update available" sheet at most once per recommended build.
Future<void> maybeShowOpsSoftUpdate(BuildContext context, WidgetRef ref) async {
  if (!ref.read(opsSoftUpdateProvider)) return;
  final cfg = ref.read(opsConfigProvider).maybeWhen(data: (v) => v, orElse: () => const <String, String>{});
  final recommended = _cfgInt(cfg, 'ops_recommended_build');
  final prefs = await SharedPreferences.getInstance();
  final key = 'ops_soft_update_dismissed_$recommended';
  if (prefs.getBool(key) == true) return;
  if (!context.mounted) return;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => const _OpsSoftUpdateSheet(),
  );
  await prefs.setBool(key, true);
}

/// Full-screen, non-dismissible "update required" block.
class OpsUpdateRequiredScreen extends ConsumerWidget {
  const OpsUpdateRequiredScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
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
                Icon(Icons.system_update_rounded, size: 72, color: AppColors.primary),
                const SizedBox(height: 24),
                Text('Update required',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
                const SizedBox(height: 12),
                Text(
                  opsUpdateRequiredText(ref.watch(opsMinBuildProvider)),
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 14, height: 1.5, color: AppColors.textSecondary),
                ),
                const SizedBox(height: 32),
                ElevatedButton(
                  onPressed: () => _openStore(ref),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  child: const Text('Download', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _OpsSoftUpdateSheet extends ConsumerWidget {
  const _OpsSoftUpdateSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
      ),
      padding: EdgeInsets.fromLTRB(24, 14, 24, 24 + MediaQuery.of(context).padding.bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 40, height: 4,
              decoration: BoxDecoration(color: AppColors.textHint, borderRadius: BorderRadius.circular(2)),
            ),
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              Icon(Icons.rocket_launch_rounded, color: AppColors.primary, size: 26),
              const SizedBox(width: 10),
              Text('Update available',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'A newer version of Pezvo Ops is available with the latest features and '
            'improvements. Update now for the best experience.',
            style: TextStyle(fontSize: 13.5, height: 1.5, color: AppColors.textSecondary),
          ),
          const SizedBox(height: 22),
          ElevatedButton(
            onPressed: () {
              _openStore(ref);
              Navigator.of(context).pop();
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 15),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
            child: const Text('Update now', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
          ),
          const SizedBox(height: 6),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text('Maybe later', style: TextStyle(color: AppColors.textSecondary, fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }
}
