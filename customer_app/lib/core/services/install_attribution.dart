import 'dart:math';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../constants/api_constants.dart';

String sanitizeCampaign(String? raw) {
  if (raw == null || raw.length > 2000) return '';
  try {
    final input = Uri.splitQueryString(raw);
    final output = <String, String>{};
    for (final key in [
      'utm_source',
      'utm_medium',
      'utm_campaign',
      'utm_term',
      'utm_content',
    ]) {
      final value = input[key]?.trim();
      if (value != null &&
          value.isNotEmpty &&
          value.length <= 120 &&
          RegExp(r'^[a-zA-Z0-9_ .-]+$').hasMatch(value) &&
          !RegExp(r'\d{8,}').hasMatch(value)) {
        output[key] = value;
      }
    }
    return Uri(queryParameters: output).query;
  } catch (_) {
    return '';
  }
}

/// Play install link a customer shares from Refer & Earn. The friend's code
/// rides in the install referrer (utm_source=referral, utm_content=CODE), so
/// Android signups get it filled in for them.
String referralInstallLink(String code) {
  final referrer =
      Uri(
        queryParameters: {
          'utm_source': 'referral',
          'utm_medium': 'share',
          'utm_content': code,
        },
      ).query;
  return Uri.https('play.google.com', '/store/apps/details', {
    'id': 'com.pezvo.customer',
    'referrer': referrer,
  }).toString();
}

/// The referral code inside a sanitized install campaign, if it came from a
/// Refer & Earn link.
String? referralCodeFromCampaign(String campaign) {
  if (campaign.isEmpty) return null;
  try {
    final q = Uri.splitQueryString(campaign);
    if (q['utm_source'] != 'referral') return null;
    final code = (q['utm_content'] ?? '').trim().toUpperCase();
    return RegExp(r'^[A-Z0-9]{8}$').hasMatch(code) ? code : null;
  } catch (_) {
    return null;
  }
}

class InstallAttribution {
  static const _channel = MethodChannel('pezvo/install_referrer');
  static Future<void>? _pending;
  static Future<void> initialize() =>
      _pending ??= _capture().whenComplete(() => _pending = null);

  // Checkout must not wait on Play services or a reporting network retry.
  static Future<String?> reportedInstallationId() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool('install_reported_v1') != true) return null;
      return prefs.getString('install_id_v1');
    } catch (_) {
      return null;
    }
  }

  static Future<String> campaign() async {
    try {
      await initialize();
      return (await SharedPreferences.getInstance()).getString(
            'install_campaign_v1',
          ) ??
          '';
    } catch (_) {
      return '';
    }
  }

  /// Friend's code from a Refer & Earn install link (Android only).
  static Future<String?> referralCode() async =>
      referralCodeFromCampaign(await campaign());

  static Future<void> _capture() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      // Only successful reads are cached; unavailable Play services retry next launch.
      if (!prefs.containsKey('install_campaign_v1')) {
        final raw = await _channel
            .invokeMethod<String>('read')
            .timeout(const Duration(seconds: 5));
        if (raw == null) return;
        await prefs.setString('install_campaign_v1', sanitizeCampaign(raw));
      }
      if (prefs.getBool('install_reported_v1') == true) return;
      var id = prefs.getString('install_id_v1');
      if (id == null) {
        final random = Random.secure();
        final bytes = List<int>.generate(16, (_) => random.nextInt(256));
        bytes[6] = (bytes[6] & 15) | 64;
        bytes[8] = (bytes[8] & 63) | 128;
        final hex =
            bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
        id =
            '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
        await prefs.setString('install_id_v1', id);
      }
      final dio = Dio(
        BaseOptions(
          baseUrl: ApiConstants.baseUrl,
          connectTimeout: const Duration(seconds: 5),
          receiveTimeout: const Duration(seconds: 5),
        ),
      );
      try {
        await dio.post(
          '/api/leads/install',
          data: {
            'installationId': id,
            'utm': prefs.getString('install_campaign_v1'),
          },
        );
        await prefs.setBool('install_reported_v1', true);
      } finally {
        dio.close();
      }
    } catch (_) {
      /* Acquisition must never prevent opening the app. */
    }
  }
}
