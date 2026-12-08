class AuthState {
  final bool isLoading;
  final bool isAuthenticated;
  final String? role;
  final String? userName;
  final String? userId;
  final String? phone;
  final String? email;
  final String? error;

  /// True when checkAuth() couldn't reach the backend (network/timeout) but the
  /// session token still exists. The UI stays on splash/offline instead of
  /// wrongly bouncing the user to /login — a real 401 clears the session.
  final bool isDegraded;

  /// Signed in with a temporary password from the admin: the app shows only
  /// "Choose your password" until it's changed.
  final bool mustChangePassword;

  const AuthState({
    this.isLoading = false,
    this.isAuthenticated = false,
    this.role,
    this.userName,
    this.userId,
    this.phone,
    this.email,
    this.error,
    this.isDegraded = false,
    this.mustChangePassword = false,
  });

  AuthState copyWith({
    bool? isLoading,
    bool? isAuthenticated,
    String? role,
    String? userName,
    String? userId,
    String? phone,
    String? email,
    String? error,
    bool? isDegraded,
    bool? mustChangePassword,
  }) {
    return AuthState(
      isLoading: isLoading ?? this.isLoading,
      isAuthenticated: isAuthenticated ?? this.isAuthenticated,
      role: role ?? this.role,
      userName: userName ?? this.userName,
      userId: userId ?? this.userId,
      phone: phone ?? this.phone,
      email: email ?? this.email,
      error: error,
      isDegraded: isDegraded ?? this.isDegraded,
      mustChangePassword: mustChangePassword ?? this.mustChangePassword,
    );
  }

  static const initial = AuthState();

  bool get isRider => role == 'Rider';
  bool get isFacilityStaff => role == 'FacilityStaff';
  bool get isAdmin => role == 'Admin';

  /// A solo staff member who runs the whole order lifecycle (pickup →
  /// facility → delivery) from one screen. Their JWT also carries Rider +
  /// FacilityStaff claims, so every /riders/me/* and /facility/* endpoint —
  /// and the screens that call them — work for an Operator token.
  bool get isOperator => role == 'Operator';
}
