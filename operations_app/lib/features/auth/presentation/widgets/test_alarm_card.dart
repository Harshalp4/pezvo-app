// "Test alarm" on the Account screen (riders, operators and shop staff).
// Lets staff check, on their own phone/tablet, that a new-job alarm really
// rings: locally (channel + sound + permission) and from the server (the
// same push a real new job sends), including with the screen locked.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pezvo_operations/core/constants/api_constants.dart';
import 'package:pezvo_operations/core/constants/app_colors.dart';
import 'package:pezvo_operations/core/network/api_response.dart';
import 'package:pezvo_operations/core/network/dio_client.dart';
import 'package:pezvo_operations/core/services/alarm_check_reminder.dart';
import 'package:pezvo_operations/core/services/battery_exemption.dart';
import 'package:pezvo_operations/core/services/fcm_service.dart';
import 'package:pezvo_operations/core/services/local_notifications_service.dart';

class TestAlarmCard extends ConsumerStatefulWidget {
  const TestAlarmCard({super.key});

  @override
  ConsumerState<TestAlarmCard> createState() => _TestAlarmCardState();
}

class _TestAlarmCardState extends ConsumerState<TestAlarmCard>
    with WidgetsBindingObserver {
  bool? _notifOn;
  bool? _batteryOk;
  bool _sending = false;
  int _countdown = 0;
  Timer? _timer;
  String? _result;
  bool _resultOk = true;

  bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refreshStatus();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Back from Android settings: show the new state.
    if (state == AppLifecycleState.resumed) _refreshStatus();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _refreshStatus() async {
    final n = await LocalNotificationsService.instance.notificationsEnabled();
    final b = _isAndroid ? await BatteryExemption.isExempt() : true;
    if (!mounted) return;
    setState(() {
      _notifOn = n;
      _batteryOk = b;
    });
  }

  Future<void> _fixNotifications() async {
    final on = await LocalNotificationsService.instance.requestPermission();
    if (!mounted) return;
    setState(() => _notifOn = on);
    if (on != true) _showBlockedHelp();
  }

  Future<void> _fixBattery() async {
    await BatteryExemption.requestExempt();
    await Future<void>.delayed(const Duration(milliseconds: 600));
    await _refreshStatus();
  }

  void _showBlockedHelp() {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Turn on notifications'),
        content: const Text(
          'Alerts are blocked for this app.\n\n'
          '1. Open your phone Settings.\n'
          '2. Tap Apps, then Pezvo Ops.\n'
          '3. Tap Notifications and turn on "Allow notifications".\n'
          '4. Make sure "Urgent pickups" is on and set to sound.\n\n'
          'Then come back here and tap "Ring on this device".',
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  Future<void> _ringHere() async {
    await LocalNotificationsService.instance.showJobAlert(
      isUrgent: false,
      title: 'Test alarm',
      body: 'If you hear this, new job alerts will ring on this device.',
      orderId: 'TEST',
      orderNumber: 'TEST',
      isTest: true,
    );
    // Today's alarm check is done (hides the reminder card on the home screen).
    ref.read(alarmCheckReminderProvider.notifier).markDone();
    if (!mounted) return;
    setState(() {
      _resultOk = true;
      _result = _notifOn == false
          ? 'Notifications are off, so it may not ring. Tap Fix above.'
          : 'Ringing now. Swipe the alert away to stop it.';
    });
  }

  void _sendLater() {
    _timer?.cancel();
    setState(() {
      _countdown = 10;
      _resultOk = true;
      _result = 'Lock the screen or close the app now.';
    });
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      if (_countdown <= 1) {
        t.cancel();
        setState(() => _countdown = 0);
        _sendFromServer();
      } else {
        setState(() => _countdown--);
      }
    });
  }

  Future<void> _sendFromServer() async {
    if (_sending) return;
    setState(() {
      _sending = true;
      _result = null;
    });
    final dio = ref.read(dioProvider);
    try {
      // Make sure this device's latest token is on the server first.
      await ref.read(fcmServiceProvider).registerWithApi(dio);
      final res = await dio.post(ApiConstants.testAlert);
      final data = res.data is Map ? (res.data as Map)['data'] : null;
      final sent = data is Map ? (data['sent'] as num?)?.toInt() ?? 0 : 0;
      final failed = data is Map ? (data['failed'] as num?)?.toInt() ?? 0 : 0;
      final reasons = data is Map && data['reasons'] is List
          ? (data['reasons'] as List).map((e) => '$e').toList()
          : const <String>[];
      final message = data is Map ? data['message']?.toString() : null;
      if (sent > 0) ref.read(alarmCheckReminderProvider.notifier).markDone();
      if (!mounted) return;
      setState(() {
        _resultOk = sent > 0;
        _result = [
          message ?? (sent > 0 ? 'Sent.' : 'Not sent.'),
          'Sent: $sent · Failed: $failed',
          if (reasons.isNotEmpty) 'Reason: ${reasons.toSet().join(', ')}',
        ].join('\n');
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _resultOk = false;
        _result = apiErrorMessage(e, fallback: 'Couldn\'t send the test.');
      });
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Widget _statusRow({
    required String label,
    required bool? ok,
    required String okText,
    required String badText,
    required VoidCallback onFix,
  }) {
    final color = ok == null
        ? AppColors.textSecondary
        : (ok ? const Color(0xFF059669) : AppColors.red);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Icon(
            ok == null
                ? Icons.help_outline
                : (ok ? Icons.check_circle : Icons.error),
            size: 20,
            color: color,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label,
                    style: TextStyle(
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.w600)),
                Text(
                  ok == null ? 'Checking…' : (ok ? okText : badText),
                  style: TextStyle(color: color, fontSize: 13),
                ),
              ],
            ),
          ),
          if (ok == false)
            SizedBox(
              height: 44,
              child: OutlinedButton(onPressed: onFix, child: const Text('Fix')),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('test-alarm-card'),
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
            'Test alarm',
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Check that new job alerts ring on this device.',
            style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
          ),
          const SizedBox(height: 12),
          _statusRow(
            label: 'Notifications',
            ok: _notifOn,
            okText: 'Allowed',
            badText: 'Blocked. Alerts can\'t ring.',
            onFix: _fixNotifications,
          ),
          if (_isAndroid)
            _statusRow(
              label: 'Battery saver',
              ok: _batteryOk,
              okText: 'App can ring when closed',
              badText: 'May stop alerts when the app is closed',
              onFix: _fixBattery,
            ),
          const SizedBox(height: 4),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: FilledButton.icon(
              key: const ValueKey('ring-here'),
              onPressed: _ringHere,
              icon: const Icon(Icons.notifications_active_outlined),
              label: const Text('Ring on this device'),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 48,
                  child: OutlinedButton(
                    key: const ValueKey('send-from-server'),
                    onPressed: _sending || _countdown > 0 ? null : _sendFromServer,
                    child: Text(_sending ? 'Sending…' : 'Send test from server'),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                height: 48,
                child: OutlinedButton(
                  key: const ValueKey('send-in-10'),
                  onPressed: _sending || _countdown > 0 ? null : _sendLater,
                  child: Text(_countdown > 0 ? 'In $_countdown s' : 'Send in 10 s'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'To test a locked phone: tap "Send in 10 s", then lock the screen '
            'or close the app. It should ring within a few seconds.',
            style: TextStyle(color: AppColors.textSecondary, fontSize: 12.5),
          ),
          if (_result != null) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: (_resultOk ? const Color(0xFF059669) : AppColors.red)
                    .withValues(alpha: .08),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                _result!,
                style: TextStyle(
                  color: _resultOk ? const Color(0xFF047857) : AppColors.red,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
