import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:pezvo_operations/core/constants/app_colors.dart';
import 'package:pezvo_operations/core/network/dio_client.dart';

/// Remote app config (public /api/config). Ops-specific update keys:
///   ops_min_supported_build   — hard-block below this build (0 = off)
///   ops_recommended_build     — soft nudge below this build (0 = off)
///   ops_android_package_name  — Play listing id for the Update button
///   ops_ios_app_store_id      — App Store numeric id (if distributed on iOS)
/// Kept separate from the customer app's keys because the two apps version
/// independently (customer builds are ~27+, ops builds are ~5).
final _opsConfigProvider = FutureProvider<Map<String, String>>((ref) async {
  try {
    final dio = ref.watch(dioProvider);
    final res = await dio.get('/api/config');
    final body = res.data;
    if (body is Map && body['data'] is Map) {
      return (body['data'] as Map).map((k, v) => MapEntry('$k', v?.toString() ?? ''));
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

int _cfgInt(Map<String, String> cfg, String key) => int.tryParse(cfg[key] ?? '') ?? 0;

/// True when the installed build is below ops_min_supported_build → hard block.
final opsForceUpdateProvider = Provider<bool>((ref) {
  final cfg = ref.watch(_opsConfigProvider).maybeWhen(data: (v) => v, orElse: () => const <String, String>{});
  final minBuild = _cfgInt(cfg, 'ops_min_supported_build');
  if (minBuild <= 0) return false;
  final current = ref.watch(_currentBuildProvider).maybeWhen(data: (v) => v, orElse: () => 0);
  if (current <= 0) return false;
  return current < minBuild;
});

/// True when at/above the minimum but below ops_recommended_build → soft nudge.
final opsSoftUpdateProvider = Provider<bool>((ref) {
  final cfg = ref.watch(_opsConfigProvider).maybeWhen(data: (v) => v, orElse: () => const <String, String>{});
  final recommended = _cfgInt(cfg, 'ops_recommended_build');
  final minBuild = _cfgInt(cfg, 'ops_min_supported_build');
  if (recommended <= 0) return false;
  final current = ref.watch(_currentBuildProvider).maybeWhen(data: (v) => v, orElse: () => 0);
  if (current <= 0) return false;
  if (minBuild > 0 && current < minBuild) return false;
  return current < recommended;
});

Future<void> _openStore(WidgetRef ref) async {
  final cfg = ref.read(_opsConfigProvider).maybeWhen(data: (v) => v, orElse: () => const <String, String>{});
  Uri? uri;
  if (Platform.isIOS) {
    final id = (cfg['ops_ios_app_store_id'] ?? '').trim();
    if (id.isNotEmpty) uri = Uri.parse('https://apps.apple.com/app/id$id');
  } else if (Platform.isAndroid) {
    final pkg = (cfg['ops_android_package_name'] ?? 'in.pezvo.pezvo_operations').trim();
    if (pkg.isNotEmpty) uri = Uri.parse('https://play.google.com/store/apps/details?id=$pkg');
  }
  if (uri != null && await canLaunchUrl(uri)) {
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }
}

/// Show the soft "Update available" sheet at most once per recommended build.
Future<void> maybeShowOpsSoftUpdate(BuildContext context, WidgetRef ref) async {
  if (!ref.read(opsSoftUpdateProvider)) return;
  final cfg = ref.read(_opsConfigProvider).maybeWhen(data: (v) => v, orElse: () => const <String, String>{});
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
                  'A newer version of Pezvo Ops is required to continue. '
                  'Please update to the latest version to keep taking jobs.',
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
                  child: const Text('Update now', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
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
