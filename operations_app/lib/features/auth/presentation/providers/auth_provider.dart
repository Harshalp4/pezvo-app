import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../../core/services/signalr_service.dart';
import '../../../rider/presentation/providers/rider_provider.dart';
import '../../../facility/presentation/providers/facility_provider.dart';
import '../../data/auth_repository.dart';
import '../../domain/models/auth_state.dart';

final authProvider = StateNotifierProvider<AuthNotifier, AuthState>((ref) {
  final repository = ref.read(authRepositoryProvider);
  return AuthNotifier(repository, ref);
});

class AuthNotifier extends StateNotifier<AuthState> {
  final AuthRepository _repository;
  final Ref _ref;

  AuthNotifier(this._repository, this._ref) : super(AuthState.initial);

  static const _mustChangeKey = 'staff_must_change_password';

  /// The temporary password typed at sign-in, kept in memory only so the
  /// "Choose your password" screen doesn't ask for it again.
  String? _tempPassword;
  String? get tempPassword => _tempPassword;

  Future<void> _setMustChange(bool v) async {
    try {
      final p = await SharedPreferences.getInstance();
      v ? await p.setBool(_mustChangeKey, true) : await p.remove(_mustChangeKey);
    } catch (_) {}
  }

  Future<bool> _readMustChange() async {
    try {
      return (await SharedPreferences.getInstance()).getBool(_mustChangeKey) ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Registered staff sign in with phone + password.
  Future<void> loginWithPassword(String phone, String password, {String? fcmToken}) async {
    state = state.copyWith(isLoading: true, error: null);
    final response = await _repository.passwordLogin(phone, password, fcmToken: fcmToken);
    if (response.success && response.data != null) {
      final data = response.data!;
      final user = data['user'] as Map<String, dynamic>?;
      final mustChange = data['mustChangePassword'] as bool? ?? false;
      _tempPassword = mustChange ? password : null;
      await _setMustChange(mustChange);
      state = state.copyWith(
        isLoading: false,
        isAuthenticated: true,
        role: user?['role'] as String?,
        userName: user?['name'] as String? ?? '',
        userId: user?['id']?.toString() ?? '',
        phone: user?['phone'] as String?,
        email: user?['email'] as String?,
        mustChangePassword: mustChange,
      );
      unawaited(refreshPermissions());
    } else {
      state = state.copyWith(
        isLoading: false,
        error: response.message.isNotEmpty ? response.message : 'Login failed',
      );
    }
  }

  /// Reload this login's permission keys (shows / hides "Stop alarm").
  Future<void> refreshPermissions() async {
    final perms = await _repository.getPermissions();
    if (state.isAuthenticated) state = state.copyWith(permissions: perms);
  }

  /// Returns null on success, otherwise a message to show.
  Future<String?> changePassword(String current, String next) async {
    final error = await _repository.changePassword(current, next);
    if (error == null) {
      _tempPassword = null;
      await _setMustChange(false);
      state = state.copyWith(mustChangePassword: false, error: null);
    }
    return error;
  }

  /// Request an OTP for the staff [email]. Returns null on success, error
  /// message on failure (e.g. "Not registered. Contact your admin.").
  Future<String?> sendOtp(String email) async {
    state = state.copyWith(isLoading: true, error: null);
    final response = await _repository.sendOtp(email);
    state = state.copyWith(isLoading: false);
    if (response.success) return null;
    state = state.copyWith(error: response.message);
    return response.message.isNotEmpty ? response.message : 'Failed to send OTP';
  }

  Future<void> login(String email, String otp, {String? fcmToken}) async {
    state = state.copyWith(isLoading: true, error: null);

    final response = await _repository.login(email, otp, fcmToken: fcmToken);

    if (response.success && response.data != null) {
      // API returns: { data: { accessToken, refreshToken, user: { id, role, name, ... } } }
      final data = response.data!;
      final user = data['user'] as Map<String, dynamic>?;
      final role = user?['role'] as String? ?? data['role'] as String?;
      final name = user?['name'] as String? ?? data['name'] as String? ?? '';
      final userId = user?['id']?.toString() ?? data['id']?.toString() ?? '';
      final phone = user?['phone'] as String? ?? data['phone'] as String?;
      final userEmail = user?['email'] as String? ?? data['email'] as String? ?? email;

      state = state.copyWith(
        isLoading: false,
        isAuthenticated: true,
        role: role,
        userName: name,
        userId: userId,
        phone: phone,
        email: userEmail,
      );
      unawaited(refreshPermissions());
    } else {
      state = state.copyWith(
        isLoading: false,
        error: response.message,
      );
    }
  }

  Future<void> checkAuth() async {
    state = state.copyWith(isLoading: true, error: null, isDegraded: false);

    final token = await _repository.getToken();
    if (token == null || token.isEmpty) {
      state = state.copyWith(isLoading: false, isAuthenticated: false);
      return;
    }

    final response = await _repository.getMe();

    if (response.success && response.data != null) {
      // /api/users/me returns: { data: { id, role, name, ... } }
      final userData = response.data!;
      final role = userData['role'] as String?;
      final name = userData['name'] as String? ?? '';
      final userId = userData['id']?.toString() ?? '';
      final phone = userData['phone'] as String?;
      final email = userData['email'] as String?;
      final mustChange = await _readMustChange();

      state = state.copyWith(
        isLoading: false,
        isAuthenticated: true,
        isDegraded: false,
        mustChangePassword: mustChange,
        role: role,
        userName: name,
        userId: userId,
        phone: phone,
        email: email,
      );
      unawaited(refreshPermissions());
    } else if (response.statusCode == 401 || response.statusCode == 403) {
      // Real auth failure (and the Dio interceptor already tried a refresh):
      // the session is genuinely invalid, so clear it and route to /login.
      await _clearSession();
      state = const AuthState(isLoading: false, isAuthenticated: false);
    } else {
      // Network/timeout (or a transient 5xx): keep the stored token and enter a
      // degraded state instead of logging the user out. A retry can recover.
      state = state.copyWith(
        isLoading: false,
        isDegraded: true,
        error: response.message,
      );
    }
  }

  Future<void> logout() async {
    // 1. Remember this session's token, then end the session locally at
    //    once: tear down background work and clear the stored tokens, so a
    //    quick sign-in as someone else can't be undone by this logout.
    final oldToken = await _repository.getToken();
    await _clearSession();
    // 2. Reset auth state so listeners (router guard) redirect to /login.
    state = AuthState.initial;
    // 3. Best-effort server-side revoke (refresh tokens + FCM token) with the
    //    OLD token, in the background. It never touches local storage.
    unawaited(_repository.logoutOnServer(oldToken));
  }

  /// Disconnect SignalR, stop the rider poll timer, reset rider/facility
  /// providers, and clear stored tokens. Shared by logout and hard 401.
  Future<void> _clearSession() async {
    try {
      await _ref.read(signalRServiceProvider).disconnect();
    } catch (_) {}
    try {
      _ref.read(riderProvider.notifier).stopAndReset();
    } catch (_) {}
    _ref.invalidate(riderProvider);
    _ref.invalidate(facilityOrdersProvider);
    _tempPassword = null;
    await _setMustChange(false);
    await _repository.clearToken();
  }

  void clearError() {
    state = state.copyWith(error: null);
  }
}
