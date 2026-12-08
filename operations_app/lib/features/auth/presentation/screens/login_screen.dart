import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/config/app_version.dart';
import '../../../../core/config/env_config.dart';
import '../../../../core/network/dio_client.dart';
import '../../../../core/services/fcm_service.dart';
import '../providers/auth_provider.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  static const int _otpLength = 6;
  static const int _resendCooldownSeconds = 30;

  final _phoneController = TextEditingController();
  final _passwordController = TextEditingController();
  final _passwordFocus = FocusNode();
  bool _useEmail = false; // phone + password is the main way in
  bool _showPassword = false;
  final _emailController = TextEditingController();
  final _otpController = TextEditingController();
  final _emailFocus = FocusNode();
  final _otpFocus = FocusNode();
  bool _otpSent = false;
  int _resendSeconds = 0;
  Timer? _resendTimer;

  static final _emailRegex = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  @override
  void dispose() {
    _resendTimer?.cancel();
    _phoneController.dispose();
    _passwordController.dispose();
    _passwordFocus.dispose();
    _emailController.dispose();
    _otpController.dispose();
    _emailFocus.dispose();
    _otpFocus.dispose();
    super.dispose();
  }

  void _startResendTimer() {
    _resendTimer?.cancel();
    setState(() => _resendSeconds = _resendCooldownSeconds);
    _resendTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      setState(() {
        if (_resendSeconds > 0) _resendSeconds--;
        if (_resendSeconds == 0) timer.cancel();
      });
    });
  }

  Future<void> _sendOtp({bool isResend = false}) async {
    final email = _emailController.text.trim();
    if (!_emailRegex.hasMatch(email)) {
      _showError('Enter a valid email address');
      return;
    }
    final error = await ref.read(authProvider.notifier).sendOtp(email);
    if (!mounted) return;
    if (error != null) {
      _showError(error);
      return;
    }
    setState(() {
      _otpSent = true;
      if (isResend) _otpController.clear();
    });
    _startResendTimer();
    _otpFocus.requestFocus();
  }

  Future<void> _login() async {
    final email = _emailController.text.trim();
    final otp = _otpController.text.trim();

    if (!_emailRegex.hasMatch(email)) {
      _showError('Enter a valid email address');
      return;
    }
    if (otp.length != _otpLength) {
      _showError('Enter the $_otpLength-digit OTP');
      return;
    }

    // Pass the FCM token along if push is already set up; the post-login
    // registerWithApi call below remains the fallback path.
    final fcmToken = ref.read(fcmServiceProvider).currentToken;
    await ref.read(authProvider.notifier).login(email, otp, fcmToken: fcmToken);
    if (!mounted) return;

    final state = ref.read(authProvider);
    if (state.error != null) {
      _showError(state.error!);
      return;
    }
    if (state.isAuthenticated) {
      _navigateByRole(state.role);
    }
  }

  /// "+91 98765 43210", "098765..." or "9876543210" → 10 digits, else null.
  String? _tenDigitPhone(String raw) {
    var d = raw.replaceAll(RegExp(r'\D'), '');
    if (d.length == 12 && d.startsWith('91')) d = d.substring(2);
    if (d.length == 11 && d.startsWith('0')) d = d.substring(1);
    return RegExp(r'^[6-9]\d{9}$').hasMatch(d) ? d : null;
  }

  Future<void> _loginWithPassword() async {
    final phone = _tenDigitPhone(_phoneController.text);
    final password = _passwordController.text;
    if (phone == null) {
      _showError('Enter your 10-digit mobile number');
      return;
    }
    if (password.isEmpty) {
      _showError('Enter your password');
      _passwordFocus.requestFocus();
      return;
    }
    final fcmToken = ref.read(fcmServiceProvider).currentToken;
    await ref
        .read(authProvider.notifier)
        .loginWithPassword(phone, password, fcmToken: fcmToken);
    if (!mounted) return;
    final state = ref.read(authProvider);
    if (state.error != null) {
      _showError(state.error!);
      return;
    }
    if (state.isAuthenticated) {
      _passwordController.clear();
      _navigateByRole(state.role);
    }
  }

  void _changeEmail() {
    _resendTimer?.cancel();
    setState(() {
      _otpSent = false;
      _resendSeconds = 0;
      _otpController.clear();
    });
    _emailFocus.requestFocus();
  }

  void _showError(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg, style: const TextStyle(color: Colors.white)),
        backgroundColor: AppColors.red,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        margin: const EdgeInsets.all(16),
      ),
    );
  }

  Widget _buildEnvToggle() {
    final env = ref.watch(envConfigProvider);
    final isLocal = env == ApiEnvironment.local;

    return GestureDetector(
      onTap: () => ref.read(envConfigProvider.notifier).toggle(),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: isLocal
              ? AppColors.amber.withOpacity(0.1)
              : AppColors.green.withOpacity(0.1),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isLocal
                ? AppColors.amber.withOpacity(0.3)
                : AppColors.green.withOpacity(0.3),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              isLocal ? Icons.computer : Icons.cloud,
              size: 14,
              color: isLocal ? AppColors.amber : AppColors.green,
            ),
            const SizedBox(width: 6),
            Text(
              'API: ${env.label}',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: isLocal ? AppColors.amber : AppColors.green,
              ),
            ),
            const SizedBox(width: 4),
            Icon(
              Icons.swap_horiz,
              size: 14,
              color: isLocal ? AppColors.amber : AppColors.green,
            ),
          ],
        ),
      ),
    );
  }

  void _navigateByRole(String? role) {
    final String target;
    switch (role) {
      case 'Rider':
        target = '/rider/dashboard';
      case 'FacilityStaff':
        target = '/facility/dashboard';
      case 'Operator':
        target = '/operator/dashboard';
      default:
        _showError('Access denied. Only Rider, Facility Staff and Operator can use this app.');
        ref.read(authProvider.notifier).logout();
        return;
    }
    // Register this device for push notifications now that we're authenticated.
    // Fire-and-forget: no-ops until a GoogleService-Info.plist is added for the
    // operations app, so this never blocks or breaks login.
    ref.read(fcmServiceProvider).registerWithApi(ref.read(dioProvider));
    final goTo = ref.read(authProvider).mustChangePassword ? '/change-password' : target;
    // Defer the shell navigation to the next frame. When switching between the
    // rider and facility StatefulShellRoutes (e.g. logging out as a rider and
    // straight back in as facility staff), navigating synchronously mounts the
    // new shell before the framework has finalized the previous shell's
    // now-inactive element tree, throwing GlobalKey lifecycle assertions
    // ("_elements.contains(element)" / "_lifecycleState == inactive"). Waiting
    // one frame lets finalizeTree dispose the old shell first.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.go(goTo);
    });
  }

  /// Six OTP boxes driven by one invisible TextField, so typing auto-advances
  /// and backspace naturally walks back through the boxes.
  Widget _buildOtpBoxes() {
    final otp = _otpController.text;

    return GestureDetector(
      onTap: () => _otpFocus.requestFocus(),
      child: Stack(
        children: [
          // Invisible input that actually captures the OTP.
          Positioned.fill(
            child: Opacity(
              opacity: 0,
              child: TextField(
                controller: _otpController,
                focusNode: _otpFocus,
                keyboardType: TextInputType.number,
                autofillHints: const [AutofillHints.oneTimeCode],
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(_otpLength),
                ],
                showCursor: false,
                enableInteractiveSelection: false,
                decoration: const InputDecoration(border: InputBorder.none),
                onChanged: (value) {
                  setState(() {});
                  if (value.length == _otpLength) _login();
                },
              ),
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: List.generate(_otpLength, (index) {
              final isFilled = index < otp.length;
              final isActive = _otpFocus.hasFocus &&
                  (index == otp.length ||
                      (otp.length == _otpLength && index == _otpLength - 1));
              return Container(
                width: 44,
                height: 52,
                decoration: BoxDecoration(
                  color: AppColors.surfaceLight,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: isActive
                        ? AppColors.primary
                        : isFilled
                            ? AppColors.primary.withOpacity(0.4)
                            : AppColors.border,
                    width: isActive ? 1.5 : 1,
                  ),
                ),
                child: Center(
                  child: Text(
                    isFilled ? otp[index] : '',
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 20,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              );
            }),
          ),
        ],
      ),
    );
  }

  Widget _buildResendRow() {
    final canResend = _resendSeconds == 0;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(
          "Didn't receive the code?",
          style: TextStyle(
            fontSize: 12,
            color: AppColors.textHint,
          ),
        ),
        TextButton(
          onPressed: canResend ? () => _sendOtp(isResend: true) : null,
          style: TextButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            minimumSize: const Size(0, 32),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          child: Text(
            canResend ? 'Resend OTP' : 'Resend in ${_resendSeconds}s',
            style: TextStyle(
              color: canResend ? AppColors.primary : AppColors.textHint,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authProvider);

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(height: 40),

                  // ── Logo ──
                  Container(
                    width: 72,
                    height: 72,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF0E7C8A), Color(0xFF087083)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(18),
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.primary.withOpacity(0.3),
                          blurRadius: 20,
                          offset: const Offset(0, 8),
                        ),
                      ],
                    ),
                    child: const Center(
                      child: Text(
                        'P',
                        style: TextStyle(
                          fontSize: 36,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),

                  const Text(
                    'Pezvo Operations',
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF16363C),
                      letterSpacing: -0.3,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Rider & Facility Staff Portal',
                    style: TextStyle(
                      fontSize: 13,
                      color: AppColors.textSecondary,
                      fontWeight: FontWeight.w500,
                    ),
                  ),

                  const SizedBox(height: 40),

                  // ── Login card ──
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppColors.border, width: 0.5),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.04),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _useEmail && _otpSent ? 'VERIFY OTP' : 'STAFF LOGIN',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textHint,
                            letterSpacing: 0.8,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          !_useEmail
                              ? 'Sign in with the phone number your admin registered'
                              : _otpSent
                                  ? 'Enter the 6-digit code sent to '
                                      '${_emailController.text.trim()}'
                                  : 'Enter your registered email',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.textSecondary,
                            height: 1.4,
                          ),
                        ),
                        const SizedBox(height: 16),

                        if (!_useEmail) ...[
                          Container(
                            decoration: BoxDecoration(
                              color: AppColors.surfaceLight,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: TextField(
                              controller: _phoneController,
                              keyboardType: TextInputType.phone,
                              textInputAction: TextInputAction.next,
                              autofillHints: const [AutofillHints.telephoneNumber],
                              inputFormatters: [
                                FilteringTextInputFormatter.allow(RegExp(r'[0-9+ ]')),
                                LengthLimitingTextInputFormatter(16),
                              ],
                              style: TextStyle(
                                color: AppColors.textPrimary,
                                fontSize: 15,
                                fontWeight: FontWeight.w500,
                              ),
                              decoration: InputDecoration(
                                hintText: 'Mobile number',
                                hintStyle: TextStyle(color: AppColors.textHint),
                                prefixIcon: Padding(
                                  padding: const EdgeInsets.only(left: 14, right: 4),
                                  child: Icon(Icons.phone_iphone,
                                      color: AppColors.primary, size: 20),
                                ),
                                prefixIconConstraints:
                                    const BoxConstraints(minWidth: 40),
                                border: InputBorder.none,
                                contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 16, vertical: 14),
                              ),
                              onSubmitted: (_) => _passwordFocus.requestFocus(),
                            ),
                          ),
                          const SizedBox(height: 12),
                          Container(
                            decoration: BoxDecoration(
                              color: AppColors.surfaceLight,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: TextField(
                              controller: _passwordController,
                              focusNode: _passwordFocus,
                              obscureText: !_showPassword,
                              autocorrect: false,
                              enableSuggestions: false,
                              textInputAction: TextInputAction.done,
                              autofillHints: const [AutofillHints.password],
                              style: TextStyle(
                                color: AppColors.textPrimary,
                                fontSize: 15,
                                fontWeight: FontWeight.w500,
                              ),
                              decoration: InputDecoration(
                                hintText: 'Password',
                                hintStyle: TextStyle(color: AppColors.textHint),
                                prefixIcon: Padding(
                                  padding: const EdgeInsets.only(left: 14, right: 4),
                                  child: Icon(Icons.lock_outline,
                                      color: AppColors.primary, size: 20),
                                ),
                                prefixIconConstraints:
                                    const BoxConstraints(minWidth: 40),
                                suffixIcon: IconButton(
                                  tooltip: _showPassword ? 'Hide password' : 'Show password',
                                  icon: Icon(
                                    _showPassword ? Icons.visibility_off : Icons.visibility,
                                    color: AppColors.textHint,
                                    size: 20,
                                  ),
                                  onPressed: () => setState(() => _showPassword = !_showPassword),
                                ),
                                border: InputBorder.none,
                                contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 16, vertical: 14),
                              ),
                              onSubmitted: (_) => _loginWithPassword(),
                            ),
                          ),
                          const SizedBox(height: 16),
                          SizedBox(
                            width: double.infinity,
                            height: 48,
                            child: ElevatedButton(
                              onPressed: authState.isLoading ? null : _loginWithPassword,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.primary,
                                foregroundColor: Colors.white,
                                disabledBackgroundColor:
                                    AppColors.primary.withOpacity(0.5),
                                elevation: 0,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              child: authState.isLoading
                                  ? const SizedBox(
                                      width: 20,
                                      height: 20,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : const Text(
                                      'Login',
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            'Forgot your password? Ask your admin to reset it.',
                            style: TextStyle(fontSize: 12, color: AppColors.textHint),
                          ),
                        ],

                        if (_useEmail) ...[
                        // Email field
                        Container(
                          decoration: BoxDecoration(
                            color: AppColors.surfaceLight,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: TextField(
                            controller: _emailController,
                            focusNode: _emailFocus,
                            enabled: !_otpSent,
                            keyboardType: TextInputType.emailAddress,
                            textInputAction: TextInputAction.done,
                            autocorrect: false,
                            style: TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 15,
                              fontWeight: FontWeight.w500,
                            ),
                            decoration: InputDecoration(
                              hintText: 'Email address',
                              hintStyle: TextStyle(color: AppColors.textHint),
                              prefixIcon: Padding(
                                padding: const EdgeInsets.only(left: 14, right: 4),
                                child: Icon(Icons.email_outlined,
                                    color: AppColors.primary, size: 20),
                              ),
                              prefixIconConstraints:
                                  const BoxConstraints(minWidth: 40),
                              border: InputBorder.none,
                              contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 16, vertical: 14),
                            ),
                            onSubmitted: (_) =>
                                _otpSent ? _otpFocus.requestFocus() : _sendOtp(),
                          ),
                        ),

                        if (_otpSent) ...[
                          const SizedBox(height: 16),

                          // OTP boxes (6 digits, auto-advance)
                          _buildOtpBoxes(),

                          const SizedBox(height: 8),
                          _buildResendRow(),
                        ],

                        const SizedBox(height: 12),

                        // Login / Send OTP button
                        SizedBox(
                          width: double.infinity,
                          height: 48,
                          child: ElevatedButton(
                            onPressed: authState.isLoading
                                ? null
                                : (_otpSent ? _login : _sendOtp),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.primary,
                              foregroundColor: Colors.white,
                              disabledBackgroundColor:
                                  AppColors.primary.withOpacity(0.5),
                              elevation: 0,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            child: authState.isLoading
                                ? const SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : Text(
                                    _otpSent ? 'Login' : 'Send OTP',
                                    style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                          ),
                        ),

                        if (_otpSent) ...[
                          const SizedBox(height: 12),
                          Center(
                            child: TextButton(
                              onPressed: _changeEmail,
                              child: Text(
                                'Change email',
                                style: TextStyle(
                                  color: AppColors.primary,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ),
                        ],
                        ],

                        const SizedBox(height: 4),
                        Center(
                          child: TextButton(
                            onPressed: () {
                              _resendTimer?.cancel();
                              setState(() {
                                _useEmail = !_useEmail;
                                _otpSent = false;
                                _resendSeconds = 0;
                                _otpController.clear();
                              });
                            },
                            child: Text(
                              _useEmail ? 'Use phone & password instead' : 'Use email code instead',
                              style: TextStyle(
                                color: AppColors.primary,
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 40),

                  // ── API Environment Toggle (debug builds only) ──
                  // Never shipped in release — release always targets Render.
                  if (kDebugMode) ...[
                    _buildEnvToggle(),
                    const SizedBox(height: 10),
                  ],
                  Consumer(
                    builder: (context, ref, _) {
                      final version = ref.watch(appVersionProvider);
                      return Text(
                        version.value ?? '',
                        style: TextStyle(
                          fontSize: 11,
                          color: AppColors.textHint,
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 24),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
