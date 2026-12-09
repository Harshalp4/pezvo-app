import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:pezvo_app/core/constants/app_colors.dart';
import 'package:pezvo_app/core/constants/app_text_styles.dart';
import 'package:pezvo_app/core/config/env_config.dart';
import 'package:pezvo_app/core/widgets/loading_overlay.dart';
import 'package:pezvo_app/features/auth/presentation/providers/auth_provider.dart';
import 'package:smart_auth/smart_auth.dart';
import 'package:pezvo_app/core/theme/app_color_scheme.dart';

class PhoneAuthScreen extends ConsumerStatefulWidget {
  const PhoneAuthScreen({super.key});

  @override
  ConsumerState<PhoneAuthScreen> createState() => _PhoneAuthScreenState();
}

class _PhoneAuthScreenState extends ConsumerState<PhoneAuthScreen> {
  final _phoneController = TextEditingController();
  final List<TextEditingController> _otpControllers = List.generate(
    6,
    (_) => TextEditingController(),
  );
  final List<FocusNode> _otpFocusNodes = List.generate(6, (_) => FocusNode());

  bool _isLoading = false;
  String? _errorMessage;

  bool _otpSent = false;
  String _phone = '';
  Timer? _timer;
  int _secondsLeft = 30;
  bool get _canResend => _secondsLeft == 0;

  bool get _isPhoneValid => _phoneController.text.trim().length == 10;
  String get _otpCode => _otpControllers.map((c) => c.text).join();
  bool get _isOtpComplete => _otpCode.length == 6;

  @override
  void initState() {
    super.initState();
    // Android: offer the SIM number(s) in Google's Phone Number Hint sheet
    // (no SIM permission needed). iPhone and web suggest the number from the
    // keyboard instead, via autofillHints on the field.
    WidgetsBinding.instance.addPostFrameCallback((_) => _suggestNumber());
  }

  bool _hintShown = false;

  Future<void> _suggestNumber() async {
    if (_hintShown || kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    if (_otpSent || _phoneController.text.isNotEmpty) return;
    _hintShown = true;
    try {
      final res = await SmartAuth.instance.requestPhoneNumberHint();
      final number = res.data;
      if (!mounted || !res.isSuccess || number == null) return;
      final digits = IndianMobileFormatter.normalise(number);
      if (digits.length != 10) return;
      setState(() {
        _phoneController.text = digits;
        _phoneController.selection =
            TextSelection.collapsed(offset: digits.length);
      });
    } catch (_) {
      // No Play services or no SIM: the person just types it.
    }
  }

  @override
  void dispose() {
    _phoneController.dispose();
    _timer?.cancel();
    for (final c in _otpControllers) {
      c.dispose();
    }
    for (final f in _otpFocusNodes) {
      f.dispose();
    }
    super.dispose();
  }

  // ── Send OTP ────────────────────────────────────────────────────────────────

  Future<void> _sendOtp() async {
    if (!_isPhoneValid) return;

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    _phone = '+91${_phoneController.text.trim()}';

    final error = await ref.read(authProvider.notifier).sendOtp(_phone);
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
    });
    _startCountdown();
    Future.delayed(const Duration(milliseconds: 300), () {
      if (mounted) _otpFocusNodes[0].requestFocus();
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

  // ── OTP digit handling ──────────────────────────────────────────────────────

  void _onOtpDigitChanged(int index, String value) {
    // A whole code arrived at once (iPhone/Android SMS autofill or paste):
    // spread it across the boxes from this one onwards.
    if (value.length > 1) {
      final digits = value.replaceAll(RegExp(r'\D'), '');
      for (var i = 0; i < digits.length && index + i < 6; i++) {
        _otpControllers[index + i].text = digits[i];
      }
      final last = (index + digits.length - 1).clamp(0, 5);
      _otpFocusNodes[last].requestFocus();
      setState(() {});
      if (_isOtpComplete) _verify();
      return;
    }
    if (value.length == 1 && index < 5) {
      _otpFocusNodes[index + 1].requestFocus();
    }
    if (value.isEmpty && index > 0) {
      _otpFocusNodes[index - 1].requestFocus();
    }
    setState(() {});
    if (_isOtpComplete) _verify();
  }

  // ── Verify ──────────────────────────────────────────────────────────────────

  Future<void> _verify() async {
    if (!_isOtpComplete) return;

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final container = ProviderScope.containerOf(context);
      final authNotifier = container.read(authProvider.notifier);
      await authNotifier.login(_phone, _otpCode);

      if (!mounted) return;
      final authState = container.read(authProvider);
      if (authState.hasError) {
        setState(() {
          _isLoading = false;
          _errorMessage = authState.errorMessage ?? 'Login failed';
        });
        return;
      }

      final hasName =
          authState.user?.name != null && authState.user!.name!.isNotEmpty;
      final destination = hasName ? '/home' : '/auth/setup';
      Future(() {
        if (mounted) context.go(destination);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = 'Login failed. Please try again.';
      });
    }
  }

  // ── Resend ──────────────────────────────────────────────────────────────────

  Future<void> _resendOtp() async {
    if (!_canResend) return;
    for (final c in _otpControllers) {
      c.clear();
    }
    setState(() => _otpSent = false);
    await _sendOtp();
  }

  // ── Build ───────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return LoadingOverlay(
      isLoading: _isLoading,
      message: _otpSent ? 'Verifying…' : 'Sending OTP…',
      child: Scaffold(
        backgroundColor: context.colors.background,
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Column(
              children: [
                const SizedBox(height: 40),

                // ── Branding ──
                Image.asset(
                  'assets/logo/pezvo_logo.png',
                  width: 220,
                  fit: BoxFit.contain,
                ),
                const SizedBox(height: 4),
                Text(
                  'Convenience. Cleanliness. Confidence.',
                  style: TextStyle(
                    fontSize: 12,
                    color: context.colors.textHint,
                    fontWeight: FontWeight.w500,
                  ),
                ),

                const SizedBox(height: 36),

                // ── Phone entry section ──
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Enter phone number',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: context.colors.textSecondary,
                    ),
                  ),
                ),
                const SizedBox(height: 8),

                Row(
                  children: [
                    Container(
                      height: 50,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      decoration: BoxDecoration(
                        color: context.colors.surface,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: context.colors.border,
                          width: 1.5,
                        ),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        '+91',
                        style: TextStyle(
                          color: context.colors.textPrimary,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: SizedBox(
                        height: 50,
                        child: TextFormField(
                          controller: _phoneController,
                          keyboardType: TextInputType.phone,
                          autofillHints: const [
                            AutofillHints.telephoneNumberNational,
                            AutofillHints.telephoneNumber,
                          ],
                          onTap: _suggestNumber,
                          maxLength: 10,
                          autofocus: !_otpSent,
                          enabled: !_otpSent,
                          textInputAction: TextInputAction.done,
                          onFieldSubmitted:
                              (_) => _isPhoneValid ? _sendOtp() : null,
                          inputFormatters: [
                            IndianMobileFormatter(),
                          ],
                          onChanged: (_) => setState(() {}),
                          style: TextStyle(
                            color: context.colors.textPrimary,
                            fontSize: 16,
                            letterSpacing: 1.5,
                            fontWeight: FontWeight.w500,
                          ),
                          cursorColor: context.colors.primary,
                          decoration: InputDecoration(
                            hintText: '98765 43210',
                            hintStyle: TextStyle(
                              color: context.colors.textHint,
                              fontSize: 15,
                              letterSpacing: 1,
                            ),
                            fillColor: context.colors.surface,
                            filled: true,
                            counterText: '',
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 14,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: BorderSide(
                                color: context.colors.border,
                                width: 1.5,
                              ),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: BorderSide(
                                color: context.colors.border,
                                width: 1.5,
                              ),
                            ),
                            disabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: BorderSide(
                                color: context.colors.border,
                                width: 1.5,
                              ),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: BorderSide(
                                color: context.colors.primary,
                                width: 1.5,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 20),

                _GradientButton(
                  label: 'Send OTP',
                  onPressed: _isPhoneValid && !_otpSent ? _sendOtp : null,
                ),

                const SizedBox(height: 16),

                // ── OTP Section (appears after Send OTP) ──
                if (_otpSent) ...[
                  const SizedBox(height: 32),

                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'Enter OTP',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: context.colors.textSecondary,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),

                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: List.generate(6, (index) {
                      final hasValue = _otpControllers[index].text.isNotEmpty;
                      return Padding(
                        padding: EdgeInsets.only(right: index < 5 ? 8.0 : 0),
                        child: SizedBox(
                          width: 44,
                          height: 52,
                          child: TextFormField(
                            controller: _otpControllers[index],
                            focusNode: _otpFocusNodes[index],
                            keyboardType: TextInputType.number,
                            textAlign: TextAlign.center,
                            // The SMS code is offered above the keyboard on
                            // iPhone and Android; the first box takes it all.
                            autofillHints: index == 0
                                ? const [AutofillHints.oneTimeCode]
                                : null,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                              LengthLimitingTextInputFormatter(6),
                            ],
                            style: TextStyle(
                              color: context.colors.textPrimary,
                              fontSize: 22,
                              fontWeight: FontWeight.w700,
                            ),
                            cursorColor: context.colors.primary,
                            onChanged: (v) => _onOtpDigitChanged(index, v),
                            decoration: InputDecoration(
                              counterText: '',
                              hintText: hasValue ? null : '_',
                              hintStyle: TextStyle(
                                color: context.colors.textHint,
                                fontSize: 22,
                                fontWeight: FontWeight.w700,
                              ),
                              fillColor: context.colors.surface,
                              filled: true,
                              contentPadding: EdgeInsets.zero,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(10),
                                borderSide: BorderSide(
                                  color:
                                      hasValue
                                          ? context.colors.primary
                                          : context.colors.border,
                                  width: 1.5,
                                ),
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(10),
                                borderSide: BorderSide(
                                  color:
                                      hasValue
                                          ? context.colors.primary
                                          : context.colors.border,
                                  width: 1.5,
                                ),
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(10),
                                borderSide: BorderSide(
                                  color: context.colors.primary,
                                  width: 1.5,
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    }),
                  ),

                  const SizedBox(height: 16),

                  GestureDetector(
                    onTap: _canResend ? _resendOtp : null,
                    child: Text(
                      _canResend ? 'Resend code' : 'Resend in ${_secondsLeft}s',
                      style: TextStyle(
                        fontSize: 12,
                        color:
                            _canResend
                                ? AppColors.brandBlue
                                : context.colors.textHint,
                        fontWeight:
                            _canResend ? FontWeight.w600 : FontWeight.normal,
                      ),
                    ),
                  ),
                ],

                if (_errorMessage != null) ...[
                  const SizedBox(height: 14),
                  Text(
                    _errorMessage!,
                    style: AppTextStyles.caption.copyWith(
                      color: AppColors.red,
                      fontSize: 12,
                    ),
                  ),
                ],

                if (!_otpSent) ...[
                  const SizedBox(height: 48),
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: 12),
                    child: Text(
                      'By continuing you agree to our Terms of Service & Privacy Policy',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: context.colors.textHint,
                        fontSize: 11,
                        height: 1.5,
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  // Guest browse — required by App Store Guideline 5.1.1(v):
                  // users can view the service menu without registering.
                  TextButton(
                    onPressed: () => context.push('/browse'),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                    ),
                    child: Text(
                      'Continue as guest  \u{2192}',
                      style: TextStyle(
                        color: context.colors.brandBlue,
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
                    ),
                  ),
                ],

                if (kDebugMode) ...[
                  const SizedBox(height: 16),
                  _buildEnvToggle(),
                ],

                const SizedBox(height: 24),
              ],
            ),
          ),
        ),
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
          color:
              isLocal
                  ? AppColors.amber.withOpacity(0.1)
                  : AppColors.green.withOpacity(0.1),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color:
                isLocal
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
}

// ─── Gradient CTA button ─────────────────────────────────────────────────────

class _GradientButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;

  const _GradientButton({required this.label, this.onPressed});

  @override
  Widget build(BuildContext context) {
    final isActive = onPressed != null;
    return GestureDetector(
      onTap: onPressed,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: BoxDecoration(
          gradient:
              isActive
                  ? LinearGradient(
                    colors: [AppColors.brandBlue, AppColors.brandBlueDark],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  )
                  : null,
          color: isActive ? null : context.colors.border,
          borderRadius: BorderRadius.circular(12),
          boxShadow:
              isActive
                  ? [
                    BoxShadow(
                      color: context.colors.primary.withOpacity(0.25),
                      blurRadius: 14,
                      offset: const Offset(0, 4),
                    ),
                  ]
                  : null,
        ),
        child: Text(
          label,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: isActive ? Colors.white : context.colors.textSecondary,
          ),
        ),
      ),
    );
  }
}


/// Keeps the phone field to a 10-digit Indian mobile, whatever arrives:
/// typed digits, a pasted "+91 98765 43210", "09876543210" or a keyboard /
/// SIM autofill of the full international number.
class IndianMobileFormatter extends TextInputFormatter {
  static String normalise(String raw) {
    var d = raw.replaceAll(RegExp(r'\D'), '');
    if (d.length == 12 && d.startsWith('91')) d = d.substring(2);
    if (d.length == 11 && d.startsWith('0')) d = d.substring(1);
    return d.length > 10 ? d.substring(0, 10) : d;
  }

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final d = normalise(newValue.text);
    if (d == newValue.text) return newValue;
    return TextEditingValue(
      text: d,
      selection: TextSelection.collapsed(offset: d.length),
    );
  }
}
