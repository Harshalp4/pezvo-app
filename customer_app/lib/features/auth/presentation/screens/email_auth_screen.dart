import 'dart:async';

import 'package:pezvo_app/core/widgets/brand_logo.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';
import 'package:pezvo_app/core/constants/api_constants.dart';
import 'package:pezvo_app/core/constants/app_colors.dart';
import 'package:pezvo_app/features/auth/presentation/providers/auth_provider.dart';
import 'package:pezvo_app/features/auth/presentation/after_login.dart';
import 'package:pezvo_app/features/orders/presentation/widgets/saved_booking_widgets.dart';
import 'package:pezvo_app/core/theme/app_color_scheme.dart';
import '../widgets/concierge_hero.dart';
import '../widgets/google_web_button.dart';
import '../../../../core/router/pending_checkout.dart';

class EmailAuthScreen extends ConsumerStatefulWidget {
  const EmailAuthScreen({super.key});

  @override
  ConsumerState<EmailAuthScreen> createState() => _EmailAuthScreenState();
}

class _EmailAuthScreenState extends ConsumerState<EmailAuthScreen> {
  final _emailController = TextEditingController();
  final _otpController = TextEditingController();
  final _otpFocusNode = FocusNode();
  final _emailFocusNode = FocusNode();
  final _formKey = GlobalKey<FormState>();
  Timer? _successTimer;
  bool _success = false;

  static final RegExp _emailRegex = RegExp(
    r'^[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}$',
  );

  bool _isLoading = false;
  String? _errorMessage;
  // Loading label — set per action so social sign-in doesn't say "Sending OTP".
  String _loadingMessage = 'Sending OTP…';

  bool _otpSent = false;
  String _email = '';
  Timer? _timer;
  int _secondsLeft = 30;
  bool get _canResend => _secondsLeft == 0;

  bool get _isEmailValid => _emailRegex.hasMatch(_emailController.text.trim());
  String get _otpCode => _otpController.text;
  bool get _isOtpComplete => _otpCode.length == 6;

  @override
  void initState() {
    super.initState();
    _emailFocusNode.addListener(_focusChanged);
    _otpFocusNode.addListener(_focusChanged);
    _initWebGoogle();
  }

  void _focusChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _emailController.dispose();
    _otpController.dispose();
    _emailFocusNode.dispose();
    _otpFocusNode.dispose();
    _timer?.cancel();
    _successTimer?.cancel();
    _webGoogleSub?.cancel();
    super.dispose();
  }

  // ── Send OTP ────────────────────────────────────────────────────────────────

  Future<void> _sendOtp() async {
    if (_isLoading ||
        _success ||
        !(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    setState(() {
      _isLoading = true;
      _loadingMessage = 'Sending OTP…';
      _errorMessage = null;
    });

    _email = _emailController.text.trim();

    final error = await ref.read(authProvider.notifier).sendEmailOtp(_email);
    if (!mounted) return;

    if (error != null) {
      setState(() {
        _isLoading = false;
        _errorMessage = error;
      });
      return;
    }

    setState(() {
      _isLoading = false;
      _otpSent = true;
      _otpController.clear();
    });
    _startCountdown();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _otpSent) _otpFocusNode.requestFocus();
    });
  }

  // ── Countdown ───────────────────────────────────────────────────────────────

  void _startCountdown() {
    _timer?.cancel();
    _secondsLeft = 30;
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      setState(() {
        if (_secondsLeft > 0) {
          _secondsLeft--;
        } else {
          timer.cancel();
        }
      });
    });
  }

  // ── Verify ──────────────────────────────────────────────────────────────────

  Future<void> _verify() async {
    if (_isLoading || _success || !_isOtpComplete) return;

    setState(() {
      _isLoading = true;
      _loadingMessage = 'Verifying…';
      _errorMessage = null;
    });

    try {
      final container = ProviderScope.containerOf(context);
      final authNotifier = container.read(authProvider.notifier);
      await authNotifier.loginWithEmailOtp(_email, _otpCode);

      if (!mounted) return;
      final authState = container.read(authProvider);
      if (!authState.isAuthenticated) {
        setState(() {
          _isLoading = false;
          _errorMessage = authState.errorMessage ?? 'Login failed';
        });
        return;
      }

      _completeSignIn();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = 'Login failed. Please try again.';
      });
    }
  }

  // ── Continue with Google (configured mobile platforms) ─────────────────────────────────────

  Future<void> _signInWithGoogle() async {
    if (_isLoading || _success) return;
    setState(() {
      _isLoading = true;
      _loadingMessage = 'Signing in…';
      _errorMessage = null;
    });

    try {
      final gsi = GoogleSignIn(
        serverClientId: ApiConstants.googleServerClientId,
        // iOS needs its own OAuth client id (+ REVERSED_CLIENT_ID URL scheme in
        // Info.plist); Android resolves it from the google-services config.
        clientId:
            (defaultTargetPlatform == TargetPlatform.iOS)
                ? ApiConstants.googleIosClientId
                : null,
      );
      final account = await gsi.signIn();
      if (account == null) {
        // User cancelled the picker.
        if (mounted) setState(() => _isLoading = false);
        return;
      }

      final auth = await account.authentication;
      await _finishGoogle(auth.idToken);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = 'Google sign-in failed. Please try again.';
      });
      _showSnack('Google sign-in failed. Please try again.');
    }
  }

  /// Sends a Google ID token to our API (mobile picker or the web button).
  Future<void> _finishGoogle(String? idToken) async {
    try {
      if (idToken == null) {
        if (!mounted) return;
        setState(() {
          _isLoading = false;
          _errorMessage = 'Google sign-in failed. Please try again.';
        });
        _showSnack('Google sign-in failed. Please try again.');
        return;
      }

      if (!mounted) return;
      setState(() {
        _isLoading = true;
        _loadingMessage = 'Signing in…';
        _errorMessage = null;
      });
      final container = ProviderScope.containerOf(context);
      final authNotifier = container.read(authProvider.notifier);
      await authNotifier.loginWithGoogle(idToken);

      if (!mounted) return;
      final authState = container.read(authProvider);
      if (!authState.isAuthenticated) {
        setState(() {
          _isLoading = false;
          _errorMessage = authState.errorMessage ?? 'Login failed';
        });
        _showSnack(authState.errorMessage ?? 'Login failed');
        return;
      }

      _completeSignIn();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = 'Google sign-in failed. Please try again.';
      });
      _showSnack('Google sign-in failed. Please try again.');
    }
  }

  // ── Continue with Apple (iOS only) ──────────────────────────────────────────

  Future<void> _signInWithApple() async {
    if (_isLoading || _success) return;
    setState(() {
      _isLoading = true;
      _loadingMessage = 'Signing in…';
      _errorMessage = null;
    });

    try {
      final cred = await SignInWithApple.getAppleIDCredential(
        scopes: [
          AppleIDAuthorizationScopes.email,
          AppleIDAuthorizationScopes.fullName,
        ],
      );

      final idToken = cred.identityToken;
      if (idToken == null) {
        if (!mounted) return;
        setState(() {
          _isLoading = false;
          _errorMessage = 'Apple sign-in failed. Please try again.';
        });
        _showSnack('Apple sign-in failed. Please try again.');
        return;
      }

      if (!mounted) return;
      final container = ProviderScope.containerOf(context);
      final authNotifier = container.read(authProvider.notifier);
      await authNotifier.loginWithApple(
        idToken,
        givenName: cred.givenName,
        familyName: cred.familyName,
      );

      if (!mounted) return;
      final authState = container.read(authProvider);
      if (!authState.isAuthenticated) {
        setState(() {
          _isLoading = false;
          _errorMessage = authState.errorMessage ?? 'Login failed';
        });
        _showSnack(authState.errorMessage ?? 'Login failed');
        return;
      }

      _completeSignIn();
    } on SignInWithAppleAuthorizationException catch (e) {
      // User cancelled the Apple sheet — no error surface needed.
      if (e.code == AuthorizationErrorCode.canceled) {
        if (mounted) setState(() => _isLoading = false);
        return;
      }
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = 'Apple sign-in failed. Please try again.';
      });
      _showSnack('Apple sign-in failed. Please try again.');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = 'Apple sign-in failed. Please try again.';
      });
      _showSnack('Apple sign-in failed. Please try again.');
    }
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  // ── Resend ──────────────────────────────────────────────────────────────────

  Future<void> _resendOtp() async {
    if (!_canResend || _isLoading) return;
    setState(() {
      _isLoading = true;
      _loadingMessage = 'Sending OTP…';
      _errorMessage = null;
    });
    final error = await ref.read(authProvider.notifier).sendEmailOtp(_email);
    if (!mounted) return;
    setState(() {
      _isLoading = false;
      _errorMessage = error;
      if (error == null) _otpController.clear();
    });
    if (error == null) {
      _startCountdown();
      _otpFocusNode.requestFocus();
    }
  }

  void _changeEmail() {
    if (_isLoading) return;
    _timer?.cancel();
    _otpController.clear();
    setState(() {
      _otpSent = false;
      _errorMessage = null;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _emailFocusNode.requestFocus();
    });
  }

  void _completeSignIn() {
    if (!mounted || !ref.read(authProvider).isAuthenticated) return;
    FocusManager.instance.primaryFocus?.unfocus();
    _timer?.cancel();
    TextInput.finishAutofillContext();
    setState(() {
      _isLoading = false;
      _success = true;
      _errorMessage = null;
    });
    _successTimer = Timer(
      MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 1400),
      _continueToApp,
    );
  }

  void _continueToApp() {
    if (!mounted) return;
    _successTimer?.cancel();
    final auth = ref.read(authProvider);
    if (!auth.isAuthenticated) {
      context.go('/auth/email');
      return;
    }
    // A guest who was booking continues from where they were asked to log
    // in (after the one-time profile step for new customers).
    prepareBookingAfterLogin(ref);
    if (auth.needsProfileSetup) {
      context.go('/auth/setup');
      return;
    }
    goHomeThenBooking(context);
  }

  // Web: Google's own button signs in; we listen for the account it returns.
  GoogleSignIn? _webGoogle;
  StreamSubscription<GoogleSignInAccount?>? _webGoogleSub;

  void _initWebGoogle() {
    if (!kIsWeb || ApiConstants.googleServerClientId.isEmpty) return;
    _webGoogle = GoogleSignIn(
      clientId: ApiConstants.googleServerClientId,
      scopes: const ['email', 'openid', 'profile'],
    );
    _webGoogleSub = _webGoogle!.onCurrentUserChanged.listen((account) async {
      if (account == null || _isLoading || _success) return;
      try {
        final auth = await account.authentication;
        await _finishGoogle(auth.idToken);
      } catch (_) {
        await _finishGoogle(null);
      }
    });
  }

  bool get _showWebGoogle =>
      kIsWeb && ApiConstants.googleServerClientId.isNotEmpty;

  bool get _showGoogle =>
      !kIsWeb &&
      ApiConstants.googleServerClientId.isNotEmpty &&
      (defaultTargetPlatform == TargetPlatform.android ||
          (defaultTargetPlatform == TargetPlatform.iOS &&
              ApiConstants.googleIosClientId.isNotEmpty));
  bool get _showApple =>
      !kIsWeb &&
      defaultTargetPlatform == TargetPlatform.iOS &&
      const bool.fromEnvironment('ENABLE_APPLE_SIGN_IN');

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    // A guest's booking waiting for this login.
    final savedBooking = watchSavedBooking(ref);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    final focused = _emailFocusNode.hasFocus || _otpFocusNode.hasFocus;
    final stage =
        _success
            ? ConciergeStage.success
            : _otpSent
            ? ConciergeStage.code
            : focused || _emailController.text.isNotEmpty
            ? ConciergeStage.email
            : ConciergeStage.welcome;
    return PopScope(
      canPop: !_otpSent && !_isLoading && !_success,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _otpSent && !_isLoading && !_success) _changeEmail();
      },
      child: Scaffold(
        backgroundColor: colors.background,
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final compact = keyboard || constraints.maxHeight < 600;
              final contentWidth = constraints.maxWidth.clamp(0.0, 480.0);
              // Keep the whole doorway, hands and laundry bag visible.
              // Only the keyboard/short viewport uses the miniature scene.
              final headerWidth =
                  compact ? contentWidth.clamp(0.0, 200.0) : contentWidth;
              final heroHeight = headerWidth * .75;
              return Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 480),
                  child: SingleChildScrollView(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: const EdgeInsets.fromLTRB(0, 0, 0, 24),
                    child: AutofillGroup(
                      child: Form(
                        key: _formKey,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Center(
                              child: SizedBox(
                                width: headerWidth,
                                child: ClipRRect(
                                  key: const ValueKey('login-brand-header'),
                                  borderRadius: const BorderRadius.vertical(
                                    bottom: Radius.circular(20),
                                  ),
                                  child: ColoredBox(
                                    color: AppColors.background,
                                    child: Column(
                                      children: [
                                        _brandLogo(compact),
                                        SizedBox(
                                          height: heroHeight,
                                          child: ConciergeHero(
                                            stage: stage,
                                            paused:
                                                focused ||
                                                keyboard ||
                                                _isLoading,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            SizedBox(height: compact ? 12 : 18),
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 24,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  if (_success) ...[
                                    Icon(
                                      Icons.check_circle_outline,
                                      color: colors.primary,
                                      size: 32,
                                    ),
                                    const SizedBox(height: 8),
                                  ],
                                  Semantics(
                                    header: true,
                                    liveRegion: true,
                                    child: Text(
                                      _success
                                          ? "You're in. Welcome to Pezvo."
                                          : _otpSent
                                          ? 'Check your email.'
                                          : stage == ConciergeStage.email
                                          ? "Let's get you started."
                                          : 'Your clothes. Our care.',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontSize: compact ? 23 : 25,
                                        height: 1.15,
                                        fontWeight: FontWeight.w700,
                                        color: colors.textPrimary,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    _success
                                        ? 'A little care. More free time.'
                                        : _otpSent
                                        ? 'Enter the six-digit code sent to $_email'
                                        : savedBooking ||
                                            PendingCheckout.next != null
                                        ? 'Log in to book this pickup. Takes 30 seconds. '
                                            'Your booking stays exactly as it is.'
                                        : 'Free pickup and delivery, right at your door.',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 14,
                                      height: 1.4,
                                      color: colors.textSecondary,
                                    ),
                                  ),
                                  if (!_success && savedBooking) ...[
                                    const SizedBox(height: 12),
                                    const SavedBookingPill(),
                                    if (_otpSent) ...[
                                      const SizedBox(height: 6),
                                      Text(
                                        'Even if you go to your email app and Pezvo closes, '
                                        'open it again: your booking is kept.',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          fontSize: 12,
                                          height: 1.4,
                                          color: colors.textSecondary,
                                        ),
                                      ),
                                    ],
                                  ],
                                  const SizedBox(height: 24),
                                  if (_success)
                                    _primaryButton('Continue', _continueToApp)
                                  else ...[
                                    if (_otpSent)
                                      _otpInput()
                                    else
                                      _emailInput(),
                                    if (_errorMessage != null) ...[
                                      const SizedBox(height: 12),
                                      Semantics(
                                        liveRegion: true,
                                        child: Text(
                                          _errorMessage!,
                                          style: TextStyle(
                                            color:
                                                Theme.of(
                                                  context,
                                                ).colorScheme.error,
                                            height: 1.4,
                                          ),
                                        ),
                                      ),
                                    ],
                                    const SizedBox(height: 16),
                                    _primaryButton(
                                      _isLoading
                                          ? _loadingMessage
                                          : _otpSent
                                          ? 'Verify & continue'
                                          : 'Send OTP',
                                      _isLoading
                                          ? null
                                          : _otpSent
                                          ? (_isOtpComplete ? _verify : null)
                                          : (_isEmailValid ? _sendOtp : null),
                                    ),
                                    if (_otpSent) ...[
                                      const SizedBox(height: 8),
                                      Wrap(
                                        alignment: WrapAlignment.center,
                                        spacing: 12,
                                        children: [
                                          TextButton(
                                            onPressed:
                                                _canResend && !_isLoading
                                                    ? _resendOtp
                                                    : null,
                                            child: Text(
                                              _canResend
                                                  ? 'Resend code'
                                                  : 'Resend in ${_secondsLeft}s',
                                            ),
                                          ),
                                          TextButton(
                                            onPressed:
                                                _isLoading
                                                    ? null
                                                    : _changeEmail,
                                            child: const Text('Change email'),
                                          ),
                                        ],
                                      ),
                                    ] else ...[
                                      if (_showGoogle ||
                                          _showApple ||
                                          _showWebGoogle) ...[
                                        const SizedBox(height: 18),
                                        Row(
                                          children: [
                                            Expanded(
                                              child: Divider(
                                                color: colors.border,
                                              ),
                                            ),
                                            Padding(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 12,
                                                  ),
                                              child: Text(
                                                'or continue with',
                                                style: TextStyle(
                                                  fontSize: 13,
                                                  color: colors.textSecondary,
                                                ),
                                              ),
                                            ),
                                            Expanded(
                                              child: Divider(
                                                color: colors.border,
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 14),
                                        Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          children: [
                                            if (_showWebGoogle)
                                              googleWebButton(),
                                            if (_showGoogle)
                                              _roundSocial(
                                                'Continue with Google',
                                                Image.asset(
                                                  'assets/logo/google_g.png',
                                                  width: 24,
                                                  height: 24,
                                                  excludeFromSemantics: true,
                                                ),
                                                _signInWithGoogle,
                                              ),
                                            if ((_showGoogle ||
                                                    _showWebGoogle) &&
                                                _showApple)
                                              const SizedBox(width: 18),
                                            if (_showApple)
                                              _roundSocial(
                                                'Continue with Apple',
                                                Icon(
                                                  Icons.apple,
                                                  size: 28,
                                                  color: colors.textPrimary,
                                                ),
                                                _signInWithApple,
                                              ),
                                          ],
                                        ),
                                      ],
                                      const SizedBox(height: 12),
                                      TextButton(
                                        onPressed:
                                            _isLoading
                                                ? null
                                                : () {
                                                  FocusManager
                                                      .instance
                                                      .primaryFocus
                                                      ?.unfocus();
                                                  context.push('/browse');
                                                },
                                        child: const Text(
                                          'Explore as guest  →',
                                        ),
                                      ),
                                      // DPDP Act: say what we collect and why.
                                      Padding(
                                        padding: const EdgeInsets.only(top: 6),
                                        child: Text(
                                          'By continuing you agree to Pezvo’s Terms and Privacy '
                                          'Policy. We record how the app is used, never your '
                                          'contact details, to make it better.',
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            height: 1.4,
                                            color: Theme.of(context)
                                                .colorScheme
                                                .onSurface
                                                .withValues(alpha: .6),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _brandLogo(bool compact) => SizedBox(
    width: double.infinity,
    child: BrandBand(
      logoWidth: compact ? 112 : 160,
      showTagline: !compact,
      padding:
          compact
              ? const EdgeInsets.symmetric(vertical: 10)
              : const EdgeInsets.fromLTRB(16, 18, 16, 16),
    ),
  );

  InputDecoration _decoration(String label) => InputDecoration(
    labelText: label,
    filled: true,
    fillColor: context.colors.surface,
    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(color: context.colors.textHint),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(color: context.colors.primary, width: 2),
    ),
  );

  Widget _emailInput() => TextFormField(
    key: const ValueKey('login-email'),
    controller: _emailController,
    focusNode: _emailFocusNode,
    enabled: !_isLoading,
    keyboardType: TextInputType.emailAddress,
    textInputAction: TextInputAction.send,
    autofillHints: const [AutofillHints.email],
    autocorrect: false,
    enableSuggestions: false,
    inputFormatters: [FilteringTextInputFormatter.deny(RegExp(r'\s'))],
    decoration: _decoration(
      'Email address',
    ).copyWith(hintText: 'you@example.com'),
    validator: (_) => _isEmailValid ? null : 'Enter a valid email address.',
    onChanged: (_) => setState(() => _errorMessage = null),
    onFieldSubmitted: (_) => _sendOtp(),
  );

  // One real input supports paste, autofill, screen readers, and backspace.
  // The six boxes are a decorative presentation of the same value.
  Widget _otpInput() => SizedBox(
    height: 64,
    child: Stack(
      children: [
        Positioned.fill(
          child: ExcludeSemantics(
            child: IgnorePointer(
              child: Row(
                children: List.generate(
                  6,
                  (index) => Expanded(
                    child: Container(
                      margin: EdgeInsets.only(right: index == 5 ? 0 : 8),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: context.colors.surface,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color:
                              _otpFocusNode.hasFocus &&
                                      index == _otpCode.length.clamp(0, 5)
                                  ? context.colors.primary
                                  : context.colors.textHint,
                          width:
                              _otpFocusNode.hasFocus &&
                                      index == _otpCode.length.clamp(0, 5)
                                  ? 2
                                  : 1,
                        ),
                      ),
                      child: Text(
                        index < _otpCode.length ? _otpCode[index] : '',
                        textScaler: TextScaler.noScaling,
                        style: TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w700,
                          color: context.colors.textPrimary,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        Positioned.fill(
          child: Semantics(
            label: 'Six-digit verification code',
            child: TextField(
              key: const ValueKey('login-otp'),
              controller: _otpController,
              focusNode: _otpFocusNode,
              enabled: !_isLoading,
              keyboardType: TextInputType.number,
              textInputAction: TextInputAction.done,
              autofillHints: const [AutofillHints.oneTimeCode],
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(6),
              ],
              style: const TextStyle(color: Colors.transparent),
              showCursor: false,
              enableSuggestions: false,
              autocorrect: false,
              decoration: const InputDecoration(
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                disabledBorder: InputBorder.none,
                filled: false,
                contentPadding: EdgeInsets.symmetric(vertical: 20),
              ),
              onChanged: (_) => setState(() => _errorMessage = null),
              onSubmitted: (_) => _verify(),
            ),
          ),
        ),
      ],
    ),
  );

  Widget _primaryButton(String label, VoidCallback? onPressed) => FilledButton(
    onPressed: onPressed,
    style: FilledButton.styleFrom(
      // Keep button text inheritance stable while the app theme animates.
      textStyle: const TextStyle(
        fontFamily: 'Rubik',
        fontSize: 14,
        height: 1.4,
        fontWeight: FontWeight.w700,
      ),
      backgroundColor: AppColors.primary,
      foregroundColor: Colors.white,
      minimumSize: const Size(double.infinity, 54),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (_isLoading) ...[
          const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: 12),
        ],
        Flexible(
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
      ],
    ),
  );

  /// Round icon button (Google / Apple) instead of a full-width button.
  Widget _roundSocial(String label, Widget icon, VoidCallback action) =>
      Tooltip(
        message: label,
        child: Semantics(
          button: true,
          label: label,
          excludeSemantics: true,
          child: Material(
            color: context.colors.surface,
            shape: CircleBorder(
              side: BorderSide(color: context.colors.border, width: 1.2),
            ),
            elevation: 1,
            shadowColor: Colors.black26,
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: _isLoading ? null : action,
              child: SizedBox(
                width: 56,
                height: 56,
                child: Center(child: icon),
              ),
            ),
          ),
        ),
      );
}
