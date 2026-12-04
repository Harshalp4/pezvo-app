// Explicit offline entry point. Never imported by main.dart or release auth.
// Run: flutter run -t lib/main_login_preview.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'core/services/fcm_service.dart';
import 'core/theme/app_theme.dart';
import 'features/auth/data/auth_repository.dart';
import 'features/auth/domain/models/user_model.dart';
import 'features/auth/presentation/providers/auth_provider.dart';
import 'features/auth/presentation/screens/email_auth_screen.dart';
import 'preview/pezvo_preview_app.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    ProviderScope(
      overrides: [authProvider.overrideWith((_) => _PreviewAuth())],
      child: const LoginPreviewApp(),
    ),
  );
}

class LoginPreviewApp extends StatefulWidget {
  const LoginPreviewApp({super.key});
  @override
  State<LoginPreviewApp> createState() => _LoginPreviewAppState();
}

class _LoginPreviewAppState extends State<LoginPreviewApp> {
  late final _router = GoRouter(
    initialLocation: '/auth/email',
    routes: [
      GoRoute(path: '/auth/email', builder: (_, _) => const EmailAuthScreen()),
      GoRoute(path: '/home', builder: (_, _) => const PezvoPreviewApp()),
      GoRoute(path: '/browse', builder: (_, _) => const PezvoPreviewApp()),
    ],
  );
  @override
  void dispose() {
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp.router(
    title: 'Pezvo · Login design preview',
    debugShowCheckedModeBanner: false,
    theme: AppTheme.lightTheme,
    darkTheme: AppTheme.darkTheme,
    routerConfig: _router,
    builder:
        (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
          value:
              Theme.of(context).brightness == Brightness.dark
                  ? SystemUiOverlayStyle.light
                  : SystemUiOverlayStyle.dark,
          child: ColoredBox(
            color: Theme.of(context).scaffoldBackgroundColor,
            child: SafeArea(
              child: Column(
                children: [
                  Material(
                    color: Theme.of(context).colorScheme.surface,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      child: Text(
                        'OFFLINE PREVIEW · No email sent · Test code: 123456',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.labelSmall,
                      ),
                    ),
                  ),
                  Expanded(child: child!),
                ],
              ),
            ),
          ),
        ),
  );
}

/// All preview operations are in memory. No tokens are created or persisted.
class _PreviewAuth extends AuthNotifier {
  _PreviewAuth() : super(_NoNetworkRepository(), FcmService());
  @override
  Future<String?> sendEmailOtp(String email) async {
    await Future<void>.delayed(const Duration(milliseconds: 500));
    return null;
  }

  @override
  Future<void> loginWithEmailOtp(
    String email,
    String otp, {
    String? fcmToken,
  }) async {
    await Future<void>.delayed(const Duration(milliseconds: 500));
    if (!mounted) return;
    state =
        otp == '123456'
            ? AuthState(
              status: AuthStatus.authenticated,
              user: UserModel(
                id: 'offline-preview',
                phone: 'preview',
                name: 'Guest',
                email: email,
                role: 'customer',
                referralCode: '',
              ),
            )
            : const AuthState(
              status: AuthStatus.error,
              errorMessage: 'For this offline preview, use 123456.',
            );
  }
}

class _NoNetworkRepository implements AuthRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError(
        'Network access is disabled in the login preview.',
      );
}
