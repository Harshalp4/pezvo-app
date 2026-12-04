import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/network/dio_client.dart';
import '../../data/welcome_popup_service.dart';

/// Exposes [WelcomePopupService] wired to the app's authenticated Dio client.
final welcomePopupServiceProvider = Provider<WelcomePopupService>((ref) {
  final dio = ref.watch(dioProvider);
  return WelcomePopupService(dio: dio);
});
