import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:pezvo_operations/features/garments/domain/tag_check.dart';

/// Short vibration + beep after each scan so staff don't have to look at the
/// screen: high beep = checked, double beep = already checked, low buzz =
/// problem. Failures (no audio, muted phone) are ignored.
class ScanCues {
  ScanCues._();

  static final bool _enabled =
      !kIsWeb && !Platform.environment.containsKey('FLUTTER_TEST');
  static AudioPlayer? _player;

  static Future<void> play(ScanTone tone) async {
    try {
      switch (tone) {
        case ScanTone.ok:
          await HapticFeedback.mediumImpact();
        case ScanTone.info:
          await HapticFeedback.selectionClick();
        case ScanTone.problem:
          await HapticFeedback.heavyImpact();
      }
    } catch (_) {}
    if (!_enabled) return;
    try {
      final p = _player ??= AudioPlayer()
        ..setPlayerMode(PlayerMode.lowLatency)
        ..setReleaseMode(ReleaseMode.stop);
      await p.stop();
      await p.play(
        AssetSource(switch (tone) {
          ScanTone.ok => 'sounds/scan_ok.wav',
          ScanTone.info => 'sounds/scan_warn.wav',
          ScanTone.problem => 'sounds/scan_error.wav',
        }),
        volume: 0.8,
      );
    } catch (_) {}
  }
}
