import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/services.dart';

/// Loops the urgent-pickup siren + vibration until the rider acts — like
/// Uber/Ola driver alerts. It keeps ringing so a waiting ASAP order can't be
/// missed, and is stopped explicitly when the rider starts the pickup, opens /
/// dismisses the alert, or a safety cap elapses (so it never rings forever if
/// the phone is left unattended).
class UrgentAlarmService {
  UrgentAlarmService._();
  static final UrgentAlarmService instance = UrgentAlarmService._();

  final AudioPlayer _player = AudioPlayer();
  Timer? _cap;
  Timer? _vibrate;
  bool _ringing = false;

  bool get isRinging => _ringing;

  /// Start the looping siren. No-op if already ringing (a second urgent order
  /// doesn't stack another siren on top).
  Future<void> start() async {
    if (_ringing) return;
    _ringing = true;
    try {
      await _player.setReleaseMode(ReleaseMode.loop);
      await _player.play(AssetSource('sounds/urgent_alert.wav'));
    } catch (_) {
      // Audio is best-effort — the vibration + notification still fire.
    }
    // Buzz in bursts alongside the siren.
    _vibrate = Timer.periodic(const Duration(seconds: 2), (_) {
      HapticFeedback.heavyImpact();
    });
    // Safety cap: never ring longer than 60s unattended.
    _cap = Timer(const Duration(seconds: 60), stop);
  }

  /// Stop the siren + vibration. Called when the rider starts the pickup, taps
  /// the alert/bell, or the cap elapses.
  Future<void> stop() async {
    if (!_ringing) return;
    _ringing = false;
    _cap?.cancel();
    _cap = null;
    _vibrate?.cancel();
    _vibrate = null;
    try {
      await _player.stop();
    } catch (_) {}
  }
}
