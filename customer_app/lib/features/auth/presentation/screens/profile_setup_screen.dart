import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:pezvo_app/core/constants/app_colors.dart';
import 'package:pezvo_app/core/constants/app_text_styles.dart';
import 'package:pezvo_app/core/providers/app_config_provider.dart';
import 'package:pezvo_app/core/widgets/loading_overlay.dart';
import 'package:pezvo_app/features/auth/presentation/providers/auth_provider.dart';
import 'package:pezvo_app/core/router/pending_checkout.dart';
import 'package:pezvo_app/core/theme/app_color_scheme.dart';
import 'package:pezvo_app/core/services/install_attribution.dart';
import 'package:pezvo_app/features/referral/data/referral_repository.dart';
import 'package:pezvo_app/features/referral/presentation/screens/refer_screen.dart'
    show referralWelcomeText;
import 'package:pezvo_app/core/network/dio_client.dart';
import 'package:pezvo_app/features/auth/data/marketing_repository.dart';
import 'package:pezvo_app/features/auth/domain/models/heard_from.dart';
import 'package:pezvo_app/features/auth/presentation/widgets/heard_from_picker.dart';

class ProfileSetupScreen extends StatefulWidget {
  const ProfileSetupScreen({super.key});

  @override
  State<ProfileSetupScreen> createState() => _ProfileSetupScreenState();
}

class _ProfileSetupScreenState extends State<ProfileSetupScreen> {
  // A booking started as a guest opens straight after this step.
  final bool _backToBooking = PendingCheckout.next != null;
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _nameFocusNode = FocusNode();
  final _phoneFocusNode = FocusNode();
  final _referralController = TextEditingController();

  bool _isLoading = false;
  // Set once name/phone are saved, so a second tap after a refused referral
  // code doesn't redo the profile.
  bool _profileSaved = false;
  String? _errorMessage;

  // Signed in with Apple: Apple already shared the name (or chose not to), so
  // the name is never required here (App Review guideline 4).
  bool _appleSignIn = false;
  bool _nameFromAccount = false;

  // Optional "How did you hear about Pezvo?" (hidden if it can't load or
  // was answered before).
  HeardFromOptions? _heardOptions;
  HeardFromSelection _heard = const HeardFromSelection();

  bool get _canContinue =>
      (_appleSignIn || _nameController.text.trim().isNotEmpty) &&
      _phoneController.text.trim().length == 10;

  @override
  void initState() {
    super.initState();
    // Pre-fill from the signed-in user (Google/Apple already give us the name,
    // and email OTP users may have a name too) so they only fill what's missing.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final scope = ProviderScope.containerOf(context);
      scope.read(marketingRepositoryProvider).loadIfNeeded().then((o) {
        if (mounted && o != null) setState(() => _heardOptions = o);
      });
      final user = scope.read(currentUserProvider);
      if (user == null) return;
      final name = user.name ?? '';
      if (name.isNotEmpty && _nameController.text.trim().isEmpty) {
        _nameController.text = name;
        _nameFromAccount = true;
      }
      final digits = user.phone.replaceAll(RegExp(r'\D'), '');
      if (digits.isNotEmpty && _phoneController.text.trim().isEmpty) {
        _phoneController.text =
            digits.length > 10 ? digits.substring(digits.length - 10) : digits;
      }
      setState(() {});
    });
    AppleSignInMemory.read().then((apple) {
      if (mounted && apple) setState(() => _appleSignIn = true);
    });
    // A friend's Refer & Earn link (Android) carries their code: fill it in.
    InstallAttribution.referralCode().then((code) {
      if (!mounted || code == null || _referralController.text.isNotEmpty) {
        return;
      }
      setState(() => _referralController.text = code);
    });
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _nameFocusNode.dispose();
    _phoneFocusNode.dispose();
    _referralController.dispose();
    super.dispose();
  }

  Future<void> _saveProfile() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    final typedName = _nameController.text.trim();
    final name = typedName.isEmpty ? null : typedName;
    final phone = _phoneController.text.trim();

    final container = ProviderScope.containerOf(context);
    final success =
        _profileSaved ||
        await container
            .read(authProvider.notifier)
            .updateProfile(name: name, phone: phone);

    if (!mounted) return;

    if (success) {
      _profileSaved = true;
      // Optional friend's code. A refused code keeps the customer here with
      // the reason; clearing the box and saving again continues.
      final referral = _referralController.text.trim();
      if (referral.isNotEmpty) {
        final res = await container
            .read(referralRepositoryProvider)
            .applyCode(referral);
        if (!mounted) return;
        if (!res.success) {
          setState(() {
            _isLoading = false;
            _errorMessage =
                'Profile saved. Referral code not added: ${res.message ?? 'please check it'}. '
                'Fix or clear it, then tap Save again.';
          });
          return;
        }
        // Friend's welcome: "Welcome! ₹300 is in your Pezvo Cash. Riya
        // invited you." (name only when the server sends it).
        final welcome = referralWelcomeText(
          welcomeRupees: container.read(appConfigProvider).welcomeWalletAmount,
          referrerFirstName:
              container.read(referralRepositoryProvider).lastReferrerName,
        );
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(
            content: Text(welcome),
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 5),
          ),
        );
      }
      // Marketing attribution: install link signals + the optional answer
      // (a skip is recorded so the question is never asked again).
      unawaited(
        InstallAttribution.reportToAccountOnce(container.read(dioProvider)),
      );
      if (_heardOptions != null) {
        unawaited(
          container
              .read(marketingRepositoryProvider)
              .save(_heard.hasAnswer ? _heard : null),
        );
      }
      // Release the Name/Phone field focus so iOS dismisses the keyboard before
      // navigating (it otherwise stays up on the home screen after first login).
      FocusManager.instance.primaryFocus?.unfocus();
      // Navigate to splash — it checks auth state and routes to /home
      // after Riverpod state has fully settled, avoiding Duplicate GlobalKey.
      if (mounted) context.go('/splash');
    } else {
      final errorMsg = container.read(authProvider).errorMessage;
      setState(() {
        _isLoading = false;
        _errorMessage = errorMsg ?? 'Failed to save profile. Please try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return LoadingOverlay(
      isLoading: _isLoading,
      message: 'Saving profile\u2026',
      child: Scaffold(
        backgroundColor: context.colors.background,
        body: SafeArea(
          child: Column(
            children: [
              // ── App bar: ← Your Profile ──
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 14,
                ),
                decoration: BoxDecoration(
                  color: context.colors.surface,
                  border: Border(
                    bottom: BorderSide(
                      color: context.colors.divider,
                      width: 0.5,
                    ),
                  ),
                ),
                child: Row(
                  children: [
                    // Back arrow only when there is somewhere to go back to.
                    // Setup is usually the root after login (via go()), so
                    // popping is impossible, and the router redirect keeps
                    // incomplete profiles on this screen regardless.
                    if (context.canPop()) ...[
                      GestureDetector(
                        onTap: () => context.pop(),
                        child: Text(
                          '\u2190',
                          style: TextStyle(
                            fontSize: 20,
                            color: context.colors.textSecondary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                    ],
                    Text(
                      _backToBooking ? 'Almost done' : 'Your Profile',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: context.colors.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),

              // ── Body ──
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      children: [
                        const SizedBox(height: 24),

                        // A guest who was booking: one step, then back.
                        if (_backToBooking) ...[
                          Text(
                            'Almost done \u2014 then you\u2019re back to your booking',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: context.colors.primary,
                            ),
                          ),
                          const SizedBox(height: 18),
                        ],

                        // ── Avatar circle (person silhouette) ──
                        Container(
                          width: 80,
                          height: 80,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: context.colors.primary.withOpacity(0.1),
                          ),
                          child: const Center(
                            child: Text(
                              '\u{1F464}',
                              style: TextStyle(fontSize: 36),
                            ),
                          ),
                        ),

                        const SizedBox(height: 28),

                        // Hidden when Apple already gave the name.
                        if (!(_appleSignIn && _nameFromAccount)) ...[
                          // ── Full Name field ──
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              _appleSignIn
                                  ? 'Full Name (optional)'
                                  : 'Full Name',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                color: context.colors.textSecondary,
                              ),
                            ),
                          ),
                          const SizedBox(height: 6),
                          TextFormField(
                            controller: _nameController,
                            focusNode: _nameFocusNode,
                            keyboardType: TextInputType.name,
                            textCapitalization: TextCapitalization.words,
                            textInputAction: TextInputAction.next,
                            onChanged: (_) => setState(() {}),
                            onFieldSubmitted:
                                (_) => _phoneFocusNode.requestFocus(),
                            validator: (value) {
                              if (_appleSignIn &&
                                  (value == null || value.trim().isEmpty)) {
                                return null;
                              }
                              if (value == null || value.trim().isEmpty) {
                                return 'Please enter your name';
                              }
                              if (value.trim().length < 2) {
                                return 'Name must be at least 2 characters';
                              }
                              return null;
                            },
                            style: TextStyle(
                              color: context.colors.textPrimary,
                              fontSize: 14,
                            ),
                            cursorColor: context.colors.primary,
                            decoration: _inputDecor('John Doe'),
                          ),

                          const SizedBox(height: 16),
                        ],

                        // ── Phone field (required) ──
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            'Phone Number',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              color: context.colors.textSecondary,
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        TextFormField(
                          controller: _phoneController,
                          focusNode: _phoneFocusNode,
                          keyboardType: TextInputType.phone,
                          maxLength: 10,
                          textInputAction: TextInputAction.done,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                          ],
                          onChanged: (_) => setState(() {}),
                          onFieldSubmitted:
                              (_) => _canContinue ? _saveProfile() : null,
                          validator: (value) {
                            final v = value?.trim() ?? '';
                            if (v.isEmpty) {
                              return 'Please enter your phone number';
                            }
                            if (v.length != 10) {
                              return 'Enter a valid 10-digit phone number';
                            }
                            return null;
                          },
                          style: TextStyle(
                            color: context.colors.textPrimary,
                            fontSize: 14,
                          ),
                          cursorColor: context.colors.primary,
                          decoration: _inputDecor(
                            '9876543210',
                          ).copyWith(counterText: ''),
                        ),

                        const SizedBox(height: 16),

                        // ── Friend's referral code (optional) ──
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            'Referral code (optional)',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              color: context.colors.textSecondary,
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        TextFormField(
                          key: const Key('signup-referral-code'),
                          controller: _referralController,
                          textCapitalization: TextCapitalization.characters,
                          maxLength: 12,
                          textInputAction: TextInputAction.done,
                          style: TextStyle(
                            color: context.colors.textPrimary,
                            fontSize: 14,
                            letterSpacing: 1.5,
                          ),
                          cursorColor: context.colors.primary,
                          decoration: _inputDecor(
                            'Friend\u2019s code, e.g. TE8U87YG',
                          ).copyWith(counterText: ''),
                        ),
                        const SizedBox(height: 4),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Consumer(
                            builder:
                                (context, ref, _) => Text(
                                  ref
                                              .watch(appConfigProvider)
                                              .welcomeWalletAmount >
                                          0
                                      ? 'You get ₹${ref.watch(appConfigProvider).welcomeWalletAmount} welcome money in your Pezvo Cash.'
                                      : 'Your friend gets a reward when you place your first order.',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: context.colors.textHint,
                                  ),
                                ),
                          ),
                        ),

                        // ── How did you hear about Pezvo? (optional) ──
                        if (_heardOptions != null) ...[
                          const SizedBox(height: 20),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              'How did you hear about Pezvo? (optional)',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                color: context.colors.textSecondary,
                              ),
                            ),
                          ),
                          const SizedBox(height: 6),
                          HeardFromPicker(
                            options: _heardOptions!,
                            selection: _heard,
                            onChanged: (v) => setState(() => _heard = v),
                          ),
                        ],

                        const SizedBox(height: 20),

                        // ── Student Discount Card (dashed teal border) ──
                        CustomPaint(
                          painter: _DashedBorderPainter(
                            color: context.colors.primary,
                            strokeWidth: 1.5,
                            dashWidth: 6,
                            dashGap: 4,
                            borderRadius: 10,
                          ),
                          child: Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(10),
                              color: context.colors.primary.withOpacity(0.04),
                            ),
                            child: Row(
                              children: [
                                const Text(
                                  '\u{1F393}',
                                  style: TextStyle(fontSize: 22),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Student Discount',
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                          color: context.colors.primary,
                                        ),
                                      ),
                                      SizedBox(height: 2),
                                      // % from admin Settings (student_discount_percent).
                                      Consumer(
                                        builder:
                                            (context, ref, _) => Text(
                                              'Get ${ref.watch(appConfigProvider).studentDiscountPercent}% off \u2014 verify your college ID in Profile',
                                              style: TextStyle(
                                                fontSize: 11,
                                                color:
                                                    context
                                                        .colors
                                                        .textSecondary,
                                              ),
                                            ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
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

                        const SizedBox(height: 32),

                        // ── Save Profile button ──
                        _GradientButton(
                          label:
                              _backToBooking
                                  ? 'Back to my booking \u2192'
                                  : 'Save Profile',
                          onPressed: _canContinue ? _saveProfile : null,
                        ),

                        const SizedBox(height: 40),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  InputDecoration _inputDecor(String hint) {
    return InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(color: context.colors.textHint, fontSize: 14),
      fillColor: context.colors.surface,
      filled: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: context.colors.border, width: 1.5),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: context.colors.border, width: 1.5),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: context.colors.primary, width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: AppColors.red, width: 1),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: AppColors.red, width: 1.5),
      ),
      errorStyle: AppTextStyles.caption.copyWith(color: AppColors.red),
    );
  }
}

// ─── Dashed border painter ───────────────────────────────────────────────────

class _DashedBorderPainter extends CustomPainter {
  final Color color;
  final double strokeWidth;
  final double dashWidth;
  final double dashGap;
  final double borderRadius;

  _DashedBorderPainter({
    required this.color,
    required this.strokeWidth,
    required this.dashWidth,
    required this.dashGap,
    required this.borderRadius,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint =
        Paint()
          ..color = color
          ..strokeWidth = strokeWidth
          ..style = PaintingStyle.stroke;

    final rrect = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, 0, size.width, size.height),
      Radius.circular(borderRadius),
    );

    final path = Path()..addRRect(rrect);
    final metrics = path.computeMetrics();

    for (final metric in metrics) {
      double distance = 0;
      while (distance < metric.length) {
        final nextDash = math.min(distance + dashWidth, metric.length);
        canvas.drawPath(metric.extractPath(distance, nextDash), paint);
        distance = nextDash + dashGap;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedBorderPainter old) =>
      color != old.color || strokeWidth != old.strokeWidth;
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
