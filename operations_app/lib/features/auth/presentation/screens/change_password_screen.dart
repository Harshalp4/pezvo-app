import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/constants/app_colors.dart';
import '../providers/auth_provider.dart';

/// Shown right after signing in with a temporary password from the admin
/// (and from Account → Change password). The router keeps a must-change user
/// here until a new password is saved.
class ChangePasswordScreen extends ConsumerStatefulWidget {
  const ChangePasswordScreen({super.key});

  @override
  ConsumerState<ChangePasswordScreen> createState() => _ChangePasswordScreenState();
}

class _ChangePasswordScreenState extends ConsumerState<ChangePasswordScreen> {
  static const _minLength = 8;

  final _current = TextEditingController();
  final _next = TextEditingController();
  final _confirm = TextEditingController();
  bool _show = false;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    // Right after a temporary-password sign-in we already know it.
    final temp = ref.read(authProvider.notifier).tempPassword;
    if (temp != null) _current.text = temp;
  }

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final current = _current.text;
    final next = _next.text;
    setState(() => _error = null);
    if (current.isEmpty) return setState(() => _error = 'Enter your current password.');
    if (next.length < _minLength) {
      return setState(() => _error = 'New password must be at least $_minLength characters.');
    }
    if (next.trim() != next) return setState(() => _error = "Password can't start or end with a space.");
    if (next != _confirm.text) return setState(() => _error = "The two new passwords don't match.");
    if (next == current) return setState(() => _error = 'Choose a password different from the current one.');

    setState(() => _saving = true);
    final error = await ref.read(authProvider.notifier).changePassword(current, next);
    if (!mounted) return;
    setState(() => _saving = false);
    if (error != null) return setState(() => _error = error);

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Password changed'), behavior: SnackBarBehavior.floating),
    );
    final role = ref.read(authProvider).role;
    final home = switch (role) {
      'Rider' => '/rider/dashboard',
      'FacilityStaff' => '/facility/dashboard',
      'Operator' => '/operator/dashboard',
      _ => '/login',
    };
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(home);
    }
  }

  Widget _field(TextEditingController c, String label, {bool last = false}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        controller: c,
        obscureText: !_show,
        autocorrect: false,
        enableSuggestions: false,
        textInputAction: last ? TextInputAction.done : TextInputAction.next,
        onSubmitted: last ? (_) => _save() : null,
        decoration: InputDecoration(
          labelText: label,
          filled: true,
          fillColor: AppColors.surfaceLight,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final forced = ref.watch(authProvider.select((s) => s.mustChangePassword));
    final hasTemp = ref.read(authProvider.notifier).tempPassword != null;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(forced ? 'Choose your password' : 'Change password'),
        automaticallyImplyLeading: !forced,
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    forced
                        ? 'You signed in with a temporary password from your admin. Choose your own password to continue. Only you will know it.'
                        : 'Enter your current password, then choose a new one.',
                    style: TextStyle(color: AppColors.textSecondary, height: 1.4),
                  ),
                  const SizedBox(height: 20),
                  if (!hasTemp) _field(_current, forced ? 'Temporary password' : 'Current password'),
                  _field(_next, 'New password (at least $_minLength characters)'),
                  _field(_confirm, 'Type the new password again', last: true),
                  Row(
                    children: [
                      Checkbox(value: _show, onChanged: (v) => setState(() => _show = v ?? false)),
                      const Text('Show passwords'),
                    ],
                  ),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text(_error!, style: TextStyle(color: AppColors.red)),
                    ),
                  SizedBox(
                    height: 48,
                    child: ElevatedButton(
                      onPressed: _saving ? null : _save,
                      child: _saving
                          ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                          : const Text('Save password'),
                    ),
                  ),
                  if (forced) ...[
                    const SizedBox(height: 12),
                    TextButton(
                      onPressed: () async {
                        await ref.read(authProvider.notifier).logout();
                        if (context.mounted) context.go('/login');
                      },
                      child: const Text('Sign out'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
