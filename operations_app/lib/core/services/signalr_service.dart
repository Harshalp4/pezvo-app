import 'dart:developer' as dev;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:signalr_netcore/signalr_client.dart';
import 'package:pezvo_operations/core/constants/api_constants.dart';

typedef NotificationCallback = void Function(Map<String, dynamic> notification);

class SignalRService {
  HubConnection? _hub;
  final List<NotificationCallback> _listeners = [];
  // Fired after the transport transparently re-establishes a dropped
  // connection (withAutomaticReconnect). Listeners should re-sync any state
  // that may have changed while the socket was down and pushes were missed.
  final List<void Function()> _reconnectListeners = [];
  bool _isConnecting = false;

  Future<void> connect(String token) async {
    if (_hub != null || _isConnecting) return;
    _isConnecting = true;

    try {
      final hubUrl = '${ApiConstants.baseUrl}/hubs/notifications?access_token=$token';

      _hub = HubConnectionBuilder()
          .withUrl(hubUrl)
          .withAutomaticReconnect()
          .build();

      // On a transparent reconnect the server may have pushed events we never
      // received; notify listeners so they can refresh from the API.
      _hub!.onreconnected(({connectionId}) {
        dev.log('[SignalR] Reconnected ($connectionId)', name: 'SIGNALR');
        for (final cb in _reconnectListeners) {
          cb();
        }
      });

      _hub!.on('ReceiveNotification', (arguments) {
        if (arguments == null || arguments.isEmpty) return;
        final data = arguments[0];
        if (data is Map<String, dynamic>) {
          for (final cb in _listeners) {
            cb(data);
          }
        }
      });

      _hub!.on('NewJobAvailable', (arguments) {
        if (arguments == null || arguments.isEmpty) return;
        final data = arguments[0];
        if (data is Map<String, dynamic>) {
          for (final cb in _listeners) {
            cb({...data, '_event': 'NewJobAvailable'});
          }
        }
      });

      // OrderUpdated — backend pushes this on cancel / reschedule / delivery
      // transitions so both dashboards can refresh their lists live.
      _hub!.on('OrderUpdated', (arguments) {
        final data = (arguments != null && arguments.isNotEmpty)
            ? arguments[0]
            : null;
        final payload = data is Map<String, dynamic>
            ? {...data, '_event': 'OrderUpdated'}
            : <String, dynamic>{'_event': 'OrderUpdated'};
        for (final cb in _listeners) {
          cb(payload);
        }
      });

      await _hub!.start();
      dev.log('[SignalR] Connected to notification hub', name: 'SIGNALR');
    } catch (e) {
      dev.log('[SignalR] Connection failed: $e', name: 'SIGNALR');
      _hub = null;
    } finally {
      _isConnecting = false;
    }
  }

  void onNotification(NotificationCallback callback) {
    _listeners.add(callback);
  }

  void removeListener(NotificationCallback callback) {
    _listeners.remove(callback);
  }

  /// Register a callback fired whenever the socket transparently reconnects
  /// after a drop. Use it to re-sync state that may have gone stale.
  void onReconnected(void Function() callback) {
    _reconnectListeners.add(callback);
  }

  void removeReconnectedListener(void Function() callback) {
    _reconnectListeners.remove(callback);
  }

  Future<void> disconnect() async {
    try {
      await _hub?.stop();
    } catch (_) {}
    _hub = null;
    _listeners.clear();
    _reconnectListeners.clear();
  }

  bool get isConnected => _hub?.state == HubConnectionState.Connected;
}

final signalRServiceProvider = Provider<SignalRService>((ref) {
  final service = SignalRService();
  ref.onDispose(() => service.disconnect());
  return service;
});
