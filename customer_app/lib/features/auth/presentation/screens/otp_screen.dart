import 'dart:async';

import 'package:pezvo_app/core/widgets/brand_logo.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:pezvo_app/core/constants/app_colors.dart';
import 'package:pezvo_app/core/constants/app_text_styles.dart';
import 'package:pezvo_app/core/widgets/loading_overlay.dart';
import 'package:pezvo_app/features/auth/presentation/providers/auth_provider.dart';
import 'package:pezvo_app/core/router/pending_checkout.dart';
import 'package:pezvo_app/features/orders/presentation/providers/create_order_provider.dart';
import 'package:pezvo_app/features/orders/presentation/providers/saved_booking_provider.dart';
import 'package:pezvo_app/core/theme/app_color_scheme.dart';

class OtpScreen extends StatefulWidget {
  final String phone;
  final String verificationId;
  final int? resendToken;
  final String? autoToken;

  const OtpScreen({
    super.key,
    required this.phone,
    required this.verificationId,
    this.resendToken,
    this.autoToken,
  });

  @override
  State<OtpScreen> createState() => _OtpScreenState();
}

class _OtpScreenState extends State<OtpScreen> {
  final List<TextEditingController> _controllers = List.generate(
    6,
    (_) => TextEditingController(),
  );
  final List<FocusNode> _focusNodes = List.generate(6, (_) => FocusNode());

  bool _isLoading = false;
  String? _errorMessage;

  late Timer _timer;
  int _secondsLeft = 60;
  bool get _canResend => _secondsLeft == 0;

  @override
  void initState() {
    super.initState();
    _startCountdown();
  }

  void _startCountdown() {
    _secondsLeft = 60;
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

  @override
  void dispose() {
    _timer.cancel();
    for (final c in _controllers) {
      c.dispose();
    }
    for (final f in _focusNodes) {
      f.dispose();
    }
    super.dispose();
  }

  String get _otpCode => _controllers.map((c) => c.text).join();
  bool get _isOtpComplete => _otpCode.length == 6;

  void _onDigitChanged(int index, String value) {
    if (value.length == 1 && index < 5) {
      _focusNodes[index + 1].requestFocus();
    }
    if (value.isEmpty && index > 0) {
      _focusNodes[index - 1].requestFocus();
    }
    setState(() {});
    if (_isOtpComplete && !_isLoading) _verify();
  }

  Future<void> _verify() async {
    if (!_isOtpComplete || _isLoading) return;
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      var phone = widget.phone;
      if (!phone.startsWith('+91')) phone = '+91$phone';

      // Capture the router BEFORE the async login call so we can navigate
      // even after the widget is disposed by Riverpod state changes.
      final router = GoRouter.of(context);

      final container = ProviderScope.containerOf(context);
      final authNotifier = container.read(authProvider.notifier);
      await authNotifier.login(phone, _otpCode);

      final authState = container.read(authProvider);
      if (authState.hasError) {
        if (!mounted) return;
        setState(() {
          _isLoading = false;
          _errorMessage = authState.errorMessage ?? 'Login failed';
        });
        return;
      }

      // Cancel timer to prevent callbacks on disposed widget.
      _timer.cancel();

      // Navigate to splash — it will check auth state and route to
      // /home or /auth/setup after Riverpod state has fully settled.
      // This avoids Duplicate GlobalKey errors that happen when
      // StatefulShellRoute is built while auth state is still propagating.
      // A guest who was booking goes back to it (splash opens it).
      PendingCheckout.prepareAfterLogin(
        container.read(createOrderFlowProvider),
        hadSavedBooking: container.read(savedBookingProvider),
        needsSetup: authState.needsProfileSetup,
      );
      router.go('/splash');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = 'Login failed. Please try again.';
      });
    }
  }

  Future<void> _resendOtp() async {
    if (!_canResend) return;

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    var phone = widget.phone;
    if (!phone.startsWith('+91')) phone = '+91$phone';

    final container = ProviderScope.containerOf(context);
    final error = await container.read(authProvider.notifier).sendOtp(phone);

    if (!mounted) return;
    setState(() {
      _isLoading = false;
      _errorMessage = error;
    });
    if (error == null) {
      _startCountdown();
      _clearFields();
      _focusNodes[0].requestFocus();
    }
  }

  void _clearFields() {
    for (final c in _controllers) {
      c.clear();
    }
    _focusNodes[0].requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    return LoadingOverlay(
      isLoading: _isLoading,
      message: 'Verifying\u2026',
      child: Scaffold(
        backgroundColor: context.colors.background,
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Column(
              children: [
                const SizedBox(height: 52),

                // ── Branding (same as phone auth) ──
                const BrandBand(
                  radius: BorderRadius.all(Radius.circular(20)),
                ),

                const SizedBox(height: 40),

                // ── Enter OTP label ──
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
                const SizedBox(height: 4),
                // Sub-label: sent to phone
                Align(
                  alignment: Alignment.centerLeft,
                  child: Row(
                    children: [
                      Text(
                        'Code sent to ${_maskPhone(widget.phone)}',
                        style: TextStyle(
                          fontSize: 11,
                          color: context.colors.textHint,
                        ),
                      ),
                      const SizedBox(width: 8),
                      GestureDetector(
                        onTap: () => context.pop(),
                        child: Text(
                          'Change',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: context.colors.brandBlue,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),

                // ── 6 OTP boxes (teal border, centered, mockup style) ──
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: List.generate(6, (index) {
                    final hasFocus = _focusNodes[index].hasFocus;
                    final hasValue = _controllers[index].text.isNotEmpty;
                    return Padding(
                      padding: EdgeInsets.only(right: index < 5 ? 8.0 : 0),
                      child: SizedBox(
                        width: 46,
                        height: 52,
                        child: TextFormField(
                          controller: _controllers[index],
                          focusNode: _focusNodes[index],
                          keyboardType: TextInputType.number,
                          textAlign: TextAlign.center,
                          maxLength: 1,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                          ],
                          style: TextStyle(
                            color: context.colors.textPrimary,
                            fontSize: 22,
                            fontWeight: FontWeight.w700,
                          ),
                          cursorColor: context.colors.primary,
                          onChanged: (v) => _onDigitChanged(index, v),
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
                                    hasFocus || hasValue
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

                // ── Error ──
                if (_errorMessage != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    _errorMessage!,
                    style: AppTextStyles.caption.copyWith(
                      color: AppColors.red,
                      fontSize: 12,
                    ),
                  ),
                ],

                const SizedBox(height: 20),

                // ── Resend countdown ──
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

                const SizedBox(height: 32),

                // ── Verify button (gradient) ──
                _GradientButton(
                  label: 'Verify',
                  onPressed: _isOtpComplete ? _verify : null,
                ),

                const SizedBox(height: 24),

                // ── Help text ──
                Text(
                  'Didn\'t receive code? Check if number is correct',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: context.colors.textHint,
                    fontSize: 11,
                    height: 1.5,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _maskPhone(String phone) {
    if (phone.startsWith('+91') && phone.length == 13) {
      final digits = phone.substring(3);
      return '+91 ${digits.substring(0, 2)}XXX XX${digits.substring(7)}';
    }
    return phone;
  }
}

// ─── Gradient CTA button (shared style) ──────────────────────────────────────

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
