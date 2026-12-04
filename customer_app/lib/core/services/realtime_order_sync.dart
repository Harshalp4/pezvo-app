import 'dart:developer' as dev;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:pezvo_app/core/network/token_storage.dart';
import 'package:pezvo_app/core/services/signalr_service.dart';
import 'package:pezvo_app/features/auth/presentation/providers/auth_provider.dart';
import 'package:pezvo_app/features/orders/presentation/providers/order_provider.dart';

/// App-wide realtime order sync.
///
/// Wraps the main shell so that a SINGLE, always-on SignalR connection exists
/// while the user is authenticated. It listens for `OrderUpdated` events and
/// invalidates the relevant Riverpod providers so EVERY screen — home, the
/// orders list, order detail, and the tracker — auto-refreshes regardless of
/// which one is on screen.
///
/// This does not replace the tracker's own listener (which also shows
/// contextual snackbars); the shared [signalRServiceProvider] is a singleton,
/// so both attach to the same connection without double-connecting or leaking.
///
/// Three refresh triggers are handled here:
///  1. `OrderUpdated` push — invalidate the list and (if the payload carries an
///     orderId) that order's detail.
///  2. Reconnect — when SignalR reconnects after a drop (Render cold start /
///     network blip), catch up on anything missed while offline.
///  3. App foreground — a socket may have died while backgrounded; refresh on
///     `AppLifecycleState.resumed`.
class RealtimeOrderSync extends ConsumerStatefulWidget {
  final Widget child;

  const RealtimeOrderSync({super.key, required this.child});

  @override
  ConsumerState<RealtimeOrderSync> createState() => _RealtimeOrderSyncState();
}

class _RealtimeOrderSyncState extends ConsumerState<RealtimeOrderSync>
    with WidgetsBindingObserver {
  SignalRService? _signalR;
  bool _wasAuthenticated = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Connect after first frame so provider reads are safe.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (ref.read(authProvider).isAuthenticated) {
        _wasAuthenticated = true;
        _connect();
      }
    });
  }

  Future<void> _connect() async {
    try {
      final token = await TokenStorage().read('access_token');
      if (token == null || token.isEmpty || !mounted) return;
      final signalR = ref.read(signalRServiceProvider);
      _signalR = signalR;
      await signalR.connect(token);
      if (!mounted) return;
      signalR.onOrderUpdated(_onOrderUpdated);
      signalR.onReconnected(_onReconnected);
    } catch (e) {
      // A missing token or a hub failure must never crash the app; realtime
      // is a best-effort enhancement over manual pull-to-refresh.
      dev.log('[RealtimeSync] connect failed: $e', name: 'REALTIME');
    }
  }

  void _detach() {
    _signalR?.removeOrderUpdatedListener(_onOrderUpdated);
    _signalR?.removeReconnectedListener(_onReconnected);
  }

  /// A push arrived for some order. Refresh the list always, and the specific
  /// order's detail if the payload identifies it.
  void _onOrderUpdated(Map<String, dynamic> payload) {
    if (!mounted) return;
    ref.read(ordersListProvider.notifier).reloadQuietly();
    final orderId =
        payload['orderId']?.toString() ?? payload['OrderId']?.toString();
    if (orderId != null && orderId.isNotEmpty) {
      ref.invalidate(orderDetailProvider(orderId));
    }
  }

  /// The connection came back after a drop. We can't know what changed while we
  /// were offline, so re-fetch the list and whatever order is on screen.
  void _onReconnected() {
    _refreshEverythingActive();
  }

  void _refreshEverythingActive() {
    if (!mounted) return;
    ref.read(ordersListProvider.notifier).reloadQuietly();
    final activeId = ref.read(activeOrderIdProvider);
    if (activeId != null && activeId.isNotEmpty) {
      ref.invalidate(orderDetailProvider(activeId));
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // A socket may have died silently while backgrounded. Reconnect if the
      // service dropped, and catch up regardless.
      if (ref.read(authProvider).isAuthenticated) {
        if (_signalR == null || !(_signalR!.isConnected)) {
          _connect();
        }
        _refreshEverythingActive();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    // React to login/logout: connect on login, tear down on logout.
    ref.listen<AuthState>(authProvider, (prev, next) {
      final nowAuthed = next.isAuthenticated;
      if (nowAuthed && !_wasAuthenticated) {
        _wasAuthenticated = true;
        _connect();
      } else if (!nowAuthed && _wasAuthenticated) {
        _wasAuthenticated = false;
        _detach();
        // Drop the shared connection on logout so we don't leak it or stream a
        // stale user's events. (disconnect() is defensive / swallows errors.)
        _signalR?.disconnect();
        _signalR = null;
      }
    });

    return widget.child;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _detach();
    super.dispose();
  }
}
