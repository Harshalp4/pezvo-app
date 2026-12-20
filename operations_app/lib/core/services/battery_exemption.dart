import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Android battery optimisation can hold back a job push for minutes when the
/// app is closed. Riders and operators are asked once per app launch to leave
/// Pezvo Ops out of it, until they do.
class BatteryExemption {
  BatteryExemption._();

  static const _channel = MethodChannel('pezvo/battery');
  static bool _askedThisLaunch = false;

  static Future<bool> isExempt() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return true;
    try {
      return await _channel.invokeMethod<bool>('isExempt') ?? true;
    } catch (_) {
      return true;
    }
  }

  /// Opens Android's "let this app run in the background" prompt.
  static Future<void> requestExempt() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _channel.invokeMethod<bool>('requestExempt');
    } catch (_) {}
  }

  static Future<void> askIfNeeded(BuildContext context) async {
    if (_askedThisLaunch) return;
    _askedThisLaunch = true;
    if (await isExempt()) return;
    if (!context.mounted) return;
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Don\'t miss new pickups'),
        content: const Text(
          'Your phone\'s battery saver can stop pickup alerts from ringing '
          'when the app is closed.\n\nOn the next screen, tap "Allow" so '
          'Pezvo Ops can ring for every new pickup.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Later'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Continue'),
          ),
        ],
      ),
    );
    if (go == true) {
      try {
        await _channel.invokeMethod<bool>('requestExempt');
      } catch (_) {}
    }
  }
}
