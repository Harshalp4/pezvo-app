import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:pezvo_app/core/services/fcm_service.dart';
import 'package:pezvo_app/features/auth/data/auth_repository.dart';
import 'package:pezvo_app/features/auth/domain/models/user_model.dart';

// ─── Auth State ───────────────────────────────────────────────────────────────

enum AuthStatus { initial, loading, authenticated, unauthenticated, error }

class AuthState {
  final AuthStatus status;
  final UserModel? user;
  final String? errorMessage;

  const AuthState({
    this.status = AuthStatus.initial,
    this.user,
    this.errorMessage,
  });

  AuthState copyWith({
    AuthStatus? status,
    UserModel? user,
    String? errorMessage,
  }) {
    return AuthState(
      status: status ?? this.status,
      user: user ?? this.user,
      errorMessage: errorMessage ?? this.errorMessage,
    );
  }

  bool get isAuthenticated => status == AuthStatus.authenticated;
  bool get isLoading =>
      status == AuthStatus.loading || status == AuthStatus.initial;
  bool get isUnauthenticated => status == AuthStatus.unauthenticated;
  bool get hasError => status == AuthStatus.error;
  // Only the phone is compulsory (pickups need it). The name is asked for on
  // the same screen but Apple sign-in users are never made to type it: Apple
  // already shares it, and App Review rejects asking again.
  bool get needsProfileSetup =>
      isAuthenticated && (user?.phone == null || user!.phone.isEmpty);

  @override
  String toString() =>
      'AuthState(status: $status, user: ${user?.id}, error: $errorMessage)';
}

/// Remembers that this device signed in with Apple, so profile setup never
/// demands a name Apple already gave (or chose not to give).
class AppleSignInMemory {
  AppleSignInMemory._();
  static const _key = 'signed_in_with_apple';
  static Future<void> remember(bool value) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_key, value);
    } catch (_) {}
  }

  static Future<bool> read() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(_key) ?? false;
    } catch (_) {
      return false;
    }
  }
}

// ─── Auth Notifier ────────────────────────────────────────────────────────────

class AuthNotifier extends StateNotifier<AuthState> {
  final AuthRepository _repository;
  final FcmService _fcmService;

  AuthNotifier(this._repository, this._fcmService) : super(const AuthState());

  // ─── Initialization ─────────────────────────────────────────────────────────

  /// Called on app start to determine initial auth state.
  /// Validates the stored JWT against the server.
  Future<void> initialize() async {
    state = state.copyWith(status: AuthStatus.loading);
    try {
      final user = await _repository.validateAndGetCurrentUser();
      if (user != null) {
        state = AuthState(status: AuthStatus.authenticated, user: user);
        _registerFcmToken();
      } else {
        state = const AuthState(status: AuthStatus.unauthenticated);
      }
    } catch (_) {
      state = const AuthState(status: AuthStatus.unauthenticated);
    }
  }

  // ─── Send OTP ────────────────────────────────────────────────────────────────

  /// Trigger an SMS OTP. Does not change auth status.
  /// Returns null on success, error message on failure.
  Future<String?> sendOtp(String phone) async {
    try {
      await _repository.sendOtp(phone);
      return null;
    } on AuthException catch (e) {
      return e.message;
    } catch (_) {
      return 'Failed to send OTP. Please try again.';
    }
  }

  // ─── Send Email OTP ───────────────────────────────────────────────────────────

  /// Trigger an email OTP. Does not change auth status.
  /// Returns null on success, error message on failure.
  Future<String?> sendEmailOtp(String email) async {
    try {
      await _repository.sendEmailOtp(email);
      return null;
    } on AuthException catch (e) {
      return e.message;
    } catch (_) {
      return 'Failed to send OTP. Please try again.';
    }
  }

  // ─── Login with Email OTP ─────────────────────────────────────────────────────

  /// Verify email + OTP, get JWT + user.
  Future<void> loginWithEmailOtp(
    String email,
    String otp, {
    String? fcmToken,
  }) async {
    AppleSignInMemory.remember(false);
    state = state.copyWith(status: AuthStatus.loading, errorMessage: null);
    try {
      final authResponse = await _repository.verifyEmailOtp(
        email,
        otp,
        fcmToken: fcmToken,
      );
      state = AuthState(
        status: AuthStatus.authenticated,
        user: authResponse.user,
      );
      _registerFcmToken();
    } on AuthException catch (e) {
      state = AuthState(status: AuthStatus.error, errorMessage: e.message);
    } catch (e) {
      state = AuthState(
        status: AuthStatus.error,
        errorMessage: 'Login failed. Please try again.',
      );
    }
  }

  // ─── Login with Google ────────────────────────────────────────────────────────

  /// Verify a Google ID token, get JWT + user.
  Future<void> loginWithGoogle(String idToken, {String? fcmToken}) async {
    AppleSignInMemory.remember(false);
    state = state.copyWith(status: AuthStatus.loading, errorMessage: null);
    try {
      final authResponse = await _repository.loginWithGoogle(
        idToken,
        fcmToken: fcmToken,
      );
      state = AuthState(
        status: AuthStatus.authenticated,
        user: authResponse.user,
      );
      _registerFcmToken();
    } on AuthException catch (e) {
      state = AuthState(status: AuthStatus.error, errorMessage: e.message);
    } catch (e) {
      state = AuthState(
        status: AuthStatus.error,
        errorMessage: 'Google sign-in failed. Please try again.',
      );
    }
  }

  // ─── Login with Apple ─────────────────────────────────────────────────────────

  /// Verify an Apple identity token, get JWT + user.
  Future<void> loginWithApple(
    String identityToken, {
    String? fcmToken,
    String? givenName,
    String? familyName,
  }) async {
    state = state.copyWith(status: AuthStatus.loading, errorMessage: null);
    try {
      final authResponse = await _repository.loginWithApple(
        identityToken,
        fcmToken: fcmToken,
        givenName: givenName,
        familyName: familyName,
      );
      await AppleSignInMemory.remember(true);
      state = AuthState(
        status: AuthStatus.authenticated,
        user: authResponse.user,
      );
      _registerFcmToken();
    } on AuthException catch (e) {
      state = AuthState(status: AuthStatus.error, errorMessage: e.message);
    } catch (e) {
      state = AuthState(
        status: AuthStatus.error,
        errorMessage: 'Apple sign-in failed. Please try again.',
      );
    }
  }

  // ─── Login ───────────────────────────────────────────────────────────────────

  /// Verify phone + OTP, get JWT + user.
  Future<void> login(
    String phone,
    String otp, {
    String? fcmToken,
    String? name,
    String? email,
  }) async {
    AppleSignInMemory.remember(false);
    state = state.copyWith(status: AuthStatus.loading, errorMessage: null);
    try {
      final authResponse = await _repository.login(
        phone,
        otp,
        fcmToken: fcmToken,
        name: name,
        email: email,
      );
      state = AuthState(
        status: AuthStatus.authenticated,
        user: authResponse.user,
      );
      _registerFcmToken();
    } on AuthException catch (e) {
      state = AuthState(status: AuthStatus.error, errorMessage: e.message);
    } catch (e) {
      state = AuthState(
        status: AuthStatus.error,
        errorMessage: 'Login failed. Please try again.',
      );
    }
  }

  // ─── Logout ──────────────────────────────────────────────────────────────────

  Future<void> logout() async {
    _fcmService.removeTokenListener(_syncFcmToken);
    await _repository.logout();
    state = const AuthState(status: AuthStatus.unauthenticated);
  }

  // ─── Profile Update ──────────────────────────────────────────────────────────

  Future<bool> updateProfile({
    String? name,
    String? email,
    String? phone,
    String? gender,
    String? dateOfBirth,
  }) async {
    state = state.copyWith(status: AuthStatus.loading);
    try {
      final updatedUser = await _repository.updateProfile(
        name: name,
        email: email,
        phone: phone,
        gender: gender,
        dateOfBirth: dateOfBirth,
      );
      state = AuthState(status: AuthStatus.authenticated, user: updatedUser);
      return true;
    } on AuthException catch (e) {
      state = AuthState(
        status: AuthStatus.authenticated,
        user: state.user,
        errorMessage: e.message,
      );
      return false;
    } catch (_) {
      state = AuthState(
        status: AuthStatus.authenticated,
        user: state.user,
        errorMessage: 'Failed to update profile.',
      );
      return false;
    }
  }

  /// Reload the user profile from the server.
  Future<void> refreshUser() async {
    try {
      final user = await _repository.getProfile();
      state = AuthState(status: AuthStatus.authenticated, user: user);
    } catch (_) {
      // Keep existing state on failure
    }
  }

  /// Update FCM token (fire-and-forget, no state change).
  Future<void> updateFcmToken(String token) async {
    await _repository.updateFcmToken(token);
  }

  /// Fetch the current FCM push token and register it with the backend so the
  /// device can receive push notifications. Fire-and-forget; safe to call when
  /// Firebase/push isn't available (it just no-ops). Also keeps the token in
  /// sync on refresh.
  Future<void> _registerFcmToken() async {
    try {
      _fcmService.onToken(_syncFcmToken);
      await _fcmService.initialize();
      await _fcmService.refreshToken();
    } catch (_) {
      // Push setup must never block authentication.
    }
  }

  Future<void> _syncFcmToken(String token) {
    return _repository.updateFcmToken(token);
  }

  /// Locally record that the user accepted the given Care & Service Terms
  /// version. Best-effort UI sync so the checkout consent flips to its passive
  /// notice without a full profile refresh — the backend is the source of truth
  /// (the accepted version is sent with the order) and the next login/refresh
  /// reconciles it.
  void markTermsAccepted(String version) {
    final user = state.user;
    if (user == null || user.acceptedTermsVersion == version) return;
    state = state.copyWith(user: user.copyWith(acceptedTermsVersion: version));
  }

  /// Clear any error message without changing auth status.
  void clearError() {
    state = state.copyWith(errorMessage: null);
  }
}

// ─── Providers ────────────────────────────────────────────────────────────────

final authProvider = StateNotifierProvider<AuthNotifier, AuthState>((ref) {
  final repo = ref.watch(authRepositoryProvider);
  final fcmService = ref.watch(fcmServiceProvider);
  return AuthNotifier(repo, fcmService);
});

/// Convenience provider that exposes the current [UserModel] or null.
final currentUserProvider = Provider<UserModel?>((ref) {
  return ref.watch(authProvider).user;
});

/// True when auth is fully resolved (either authenticated or unauthenticated).
final authReadyProvider = Provider<bool>((ref) {
  final status = ref.watch(authProvider).status;
  return status != AuthStatus.initial && status != AuthStatus.loading;
});

/// True only when authenticated.
final isAuthenticatedProvider = Provider<bool>((ref) {
  return ref.watch(authProvider).isAuthenticated;
});
