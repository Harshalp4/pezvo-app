import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:pezvo_app/core/constants/app_colors.dart';
import 'package:pezvo_app/core/constants/app_text_styles.dart';
import 'package:pezvo_app/core/theme/app_color_scheme.dart';
import 'package:pezvo_app/core/widgets/loading_overlay.dart';
import 'package:pezvo_app/features/auth/presentation/providers/auth_provider.dart';

/// Full-screen "Edit Profile" page.
///
/// Editable: Full Name, Mobile Number, Gender, Date of Birth.
/// Read-only: Email (the login identity — can't be changed here).
class EditProfileScreen extends ConsumerStatefulWidget {
  const EditProfileScreen({super.key});

  @override
  ConsumerState<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends ConsumerState<EditProfileScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();

  // Wire values sent to the API. Labels shown to the user differ for
  // "Prefer not to say" (wire: "PreferNotToSay").
  static const _genderOptions = <String, String>{
    'Male': 'Male',
    'Female': 'Female',
    'Other': 'Other',
    'PreferNotToSay': 'Prefer not to say',
  };

  String? _gender; // wire value, e.g. "Male"
  DateTime? _dob;

  bool _isLoading = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    final user = ref.read(currentUserProvider);
    if (user != null) {
      _nameController.text = user.name ?? '';
      // Phone comes back as +91XXXXXXXXXX; show the last 10 digits.
      final digits = user.phone.replaceAll(RegExp(r'\D'), '');
      _phoneController.text =
          digits.length > 10 ? digits.substring(digits.length - 10) : digits;
      if (user.gender != null && _genderOptions.containsKey(user.gender)) {
        _gender = user.gender;
      }
      final dob = user.dateOfBirth;
      if (dob != null && dob.isNotEmpty) {
        _dob = DateTime.tryParse(dob);
      }
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    // Must be at least 13 years old; allow up to 100 years back.
    final maxDate = DateTime(now.year - 13, now.month, now.day);
    final minDate = DateTime(now.year - 100, 1, 1);
    final initial = _dob ?? DateTime(now.year - 20, 1, 1);

    final picked = await showDatePicker(
      context: context,
      initialDate: initial.isAfter(maxDate) ? maxDate : initial,
      firstDate: minDate,
      lastDate: maxDate,
      helpText: 'Select your date of birth',
    );
    if (picked != null) {
      setState(() => _dob = picked);
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    final name = _nameController.text.trim();
    final phone = _phoneController.text.trim();
    final dob = _dob != null ? DateFormat('yyyy-MM-dd').format(_dob!) : null;

    final success = await ref
        .read(authProvider.notifier)
        .updateProfile(
          name: name.isNotEmpty ? name : null,
          phone: phone.isNotEmpty ? phone : null,
          gender: _gender,
          dateOfBirth: dob,
        );

    if (!mounted) return;

    if (success) {
      context.pop();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Profile updated'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } else {
      final errorMsg = ref.read(authProvider).errorMessage;
      setState(() {
        _isLoading = false;
        _errorMessage =
            errorMsg ?? 'Failed to update profile. Please try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserProvider);
    final email = user?.email ?? '';

    return LoadingOverlay(
      isLoading: _isLoading,
      message: 'Saving…',
      child: Scaffold(
        backgroundColor: context.colors.background,
        appBar: AppBar(
          backgroundColor: context.colors.background,
          title: const Text('Edit Profile', style: AppTextStyles.heading2),
        ),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 8),

                  // ── Full Name ──
                  _label(context, 'Full Name'),
                  const SizedBox(height: 6),
                  TextFormField(
                    controller: _nameController,
                    keyboardType: TextInputType.name,
                    textCapitalization: TextCapitalization.words,
                    textInputAction: TextInputAction.next,
                    validator: (value) {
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

                  // ── Mobile Number ──
                  _label(context, 'Mobile Number'),
                  const SizedBox(height: 6),
                  TextFormField(
                    controller: _phoneController,
                    keyboardType: TextInputType.phone,
                    maxLength: 10,
                    textInputAction: TextInputAction.next,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    validator: (value) {
                      final v = value?.trim() ?? '';
                      if (v.isEmpty) return 'Please enter your mobile number';
                      if (v.length != 10) {
                        return 'Enter a valid 10-digit mobile number';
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

                  // ── Email (read-only) ──
                  Row(
                    children: [
                      _label(context, 'Email'),
                      const SizedBox(width: 6),
                      Text(
                        "(can't be changed)",
                        style: TextStyle(
                          fontSize: 11,
                          color: context.colors.textHint,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 14,
                    ),
                    decoration: BoxDecoration(
                      color: context.colors.border.withOpacity(0.25),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: context.colors.border,
                        width: 1.5,
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.lock_outline,
                          size: 16,
                          color: context.colors.textHint,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            email.isNotEmpty ? email : 'Not set',
                            style: TextStyle(
                              fontSize: 14,
                              color: context.colors.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 16),

                  // ── Gender ──
                  _label(context, 'Gender'),
                  const SizedBox(height: 6),
                  DropdownButtonFormField<String>(
                    initialValue: _gender,
                    isExpanded: true,
                    icon: Icon(
                      Icons.keyboard_arrow_down_rounded,
                      color: context.colors.textSecondary,
                    ),
                    dropdownColor: context.colors.surface,
                    style: TextStyle(
                      color: context.colors.textPrimary,
                      fontSize: 14,
                    ),
                    decoration: _inputDecor('Select gender'),
                    hint: Text(
                      'Select gender',
                      style: TextStyle(
                        color: context.colors.textHint,
                        fontSize: 14,
                      ),
                    ),
                    items:
                        _genderOptions.entries
                            .map(
                              (e) => DropdownMenuItem(
                                value: e.key,
                                child: Text(e.value),
                              ),
                            )
                            .toList(),
                    onChanged: (v) => setState(() => _gender = v),
                  ),

                  const SizedBox(height: 16),

                  // ── Date of Birth ──
                  _label(context, 'Date of Birth'),
                  const SizedBox(height: 6),
                  GestureDetector(
                    onTap: _pickDate,
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 14,
                      ),
                      decoration: BoxDecoration(
                        color: context.colors.surface,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: context.colors.border,
                          width: 1.5,
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.calendar_today_outlined,
                            size: 16,
                            color: context.colors.textSecondary,
                          ),
                          const SizedBox(width: 10),
                          Text(
                            _dob != null
                                ? DateFormat('dd MMM yyyy').format(_dob!)
                                : 'Select date of birth',
                            style: TextStyle(
                              fontSize: 14,
                              color:
                                  _dob != null
                                      ? context.colors.textPrimary
                                      : context.colors.textHint,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                  // ── Error ──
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

                  const SizedBox(height: 32),

                  // ── Save ──
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: _isLoading ? null : _save,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.brandBlue,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 15),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: const Text(
                        'Save',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),

                  const SizedBox(height: 40),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _label(BuildContext context, String text) {
    return Text(
      text,
      style: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w500,
        color: context.colors.textSecondary,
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
