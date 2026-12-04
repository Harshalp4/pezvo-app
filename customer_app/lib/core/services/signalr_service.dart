import 'dart:developer' as dev;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:signalr_netcore/signalr_client.dart';
import 'package:pezvo_app/core/constants/api_constants.dart';

typedef NotificationCallback = void Function(Map<String, dynamic> notification);
typedef OrderUpdatedCallback = void Function(Map<String, dynamic> payload);
typedef ReconnectedCallbackFn = void Function();

class SignalRService {
  HubConnection? _hub;
  final List<NotificationCallback> _listeners = [];
  final List<OrderUpdatedCallback> _orderUpdatedListeners = [];
  final List<ReconnectedCallbackFn> _reconnectedListeners = [];
  bool _isConnecting = false;

  Future<void> connect(String token) async {
    if (_hub != null || _isConnecting) return;
    _isConnecting = true;

    try {
      final hubUrl =
          '${ApiConstants.baseUrl}/hubs/notifications?access_token=$token';

      _hub =
          HubConnectionBuilder()
              .withUrl(hubUrl)
              .withAutomaticReconnect()
              .build();

      _hub!.on('ReceiveNotification', (arguments) {
        if (arguments == null || arguments.isEmpty) return;
        final data = arguments[0];
        if (data is Map<String, dynamic>) {
          for (final cb in _listeners) {
            cb(data);
          }
        }
      });

      // Fired by the API whenever items on the user's order change
      // (rider/facility added or edited items). Payload includes orderId,
      // totalAmount, itemCount, isAwaitingCount — the order detail screen
      // re-fetches on this signal so the bill updates live.
      _hub!.on('OrderUpdated', (arguments) {
        if (arguments == null || arguments.isEmpty) return;
        final data = arguments[0];
        if (data is Map<String, dynamic>) {
          for (final cb in _orderUpdatedListeners) {
            cb(data);
          }
        }
      });

      // When the socket drops (Render cold start / network blip) and the
      // built-in automatic-reconnect policy re-establishes it, notify
      // listeners so they can re-fetch anything that changed while we were
      // offline — server pushes sent during the gap are not replayed.
      _hub!.onreconnected(({connectionId}) {
        dev.log('[SignalR] Reconnected ($connectionId)', name: 'SIGNALR');
        for (final cb in _reconnectedListeners) {
          cb();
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

  void onOrderUpdated(OrderUpdatedCallback callback) {
    _orderUpdatedListeners.add(callback);
  }

  void removeOrderUpdatedListener(OrderUpdatedCallback callback) {
    _orderUpdatedListeners.remove(callback);
  }

  void onReconnected(ReconnectedCallbackFn callback) {
    _reconnectedListeners.add(callback);
  }

  void removeReconnectedListener(ReconnectedCallbackFn callback) {
    _reconnectedListeners.remove(callback);
  }

  Future<void> disconnect() async {
    try {
      await _hub?.stop();
    } catch (_) {}
    _hub = null;
    _listeners.clear();
    _orderUpdatedListeners.clear();
    _reconnectedListeners.clear();
  }

  bool get isConnected => _hub?.state == HubConnectionState.Connected;
}

final signalRServiceProvider = Provider<SignalRService>((ref) {
  final service = SignalRService();
  ref.onDispose(() => service.disconnect());
  return service;
});
