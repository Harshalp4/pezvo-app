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

/// utm_* labels inside a Play install referrer, e.g. from a Pezvo tracked
/// link: `utm_source=pezvo_go&utm_campaign=meta-diwali&utm_medium=meta`.
class InstallReferrerFields {
  const InstallReferrerFields({this.source, this.campaign, this.medium});
  final String? source, campaign, medium;

  bool get isEmpty => source == null && campaign == null && medium == null;

  /// Came through a pezvo.in/go/… link or QR code.
  bool get isTrackedLink => source == 'pezvo_go' && campaign != null;
}

InstallReferrerFields parseInstallReferrer(String? raw) {
  final q = Uri.splitQueryString(sanitizeCampaign(raw));
  return InstallReferrerFields(
    source: q['utm_source'],
    campaign: q['utm_campaign'],
    medium: q['utm_medium'],
  );
}

/// Body for POST /api/users/me/attribution. Null when there is nothing to
/// report (web / desktop). iOS has no install referrer: the server tries a
/// "likely" match against recent tracked-link clicks instead.
Map<String, dynamic>? installAttributionBody({
  required String platform,
  String? rawReferrer,
}) {
  if (platform == 'ios') return {'platform': 'ios'};
  if (platform != 'android') return null;
  final raw =
      rawReferrer == null || rawReferrer.length <= 500
          ? rawReferrer
          : rawReferrer.substring(0, 500);
  final f = parseInstallReferrer(raw);
  return {
    'platform': 'android',
    'installReferrer': raw,
    'utmSource': f.source,
    'utmCampaign': f.campaign,
    'utmMedium': f.medium,
  };
}

// Accept only PEZVO's known campaign links. Never forward arbitrary query data.
String webBookingCampaign(Uri landing) {
  if (landing.origin != 'https://app.pezvo.in' ||
      landing.path != '/' ||
      landing.query.length > 256) {
    return '';
  }
  const sources = {
    'google': 'business_profile',
    'palava_society': 'qr',
    'instagram': 'organic_social',
    'facebook': 'organic_social',
  };
  final labels = landing.queryParametersAll;
  for (final key in ['utm_source', 'utm_medium', 'utm_campaign']) {
    if (labels[key]?.length != 1) return '';
  }
  final source = labels['utm_source']!.single;
  final medium = labels['utm_medium']!.single;
  final campaign = labels['utm_campaign']!.single;
  if (sources[source] != medium ||
      !RegExp(r'^palava-\d{4}-\d{2}-\d{2}$').hasMatch(campaign)) {
    return '';
  }
  final date = campaign.substring(7);
  if (DateTime.tryParse(date)?.toIso8601String().split('T').first != date) {
    return '';
  }
  return 'utm_source=$source&utm_medium=$medium&utm_campaign=$campaign';
}

String _newInstallationId() {
  final random = Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 15) | 64;
  bytes[8] = (bytes[8] & 63) | 128;
  final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}

// Web attribution lives only for this booking session, never in browser storage.
class WebBookingAttribution {
  final String campaign;
  WebBookingAttribution(Uri landing) : campaign = webBookingCampaign(landing);
  String? reportedId;
  String? _id;
  Future<void> register(Future<void> Function(Map<String, String>) send) async {
    if (campaign.isEmpty || reportedId != null) return;
    try {
      _id ??= _newInstallationId();
      await send({'installationId': _id!, 'utm': campaign});
      reportedId = _id;
    } catch (_) {
      /* A failed report must never block a booking. */
    }
  }
}

class InstallAttribution {
  static WebBookingAttribution? _web;
  static void startWebSession(Uri landing) {
    if (kIsWeb) _web = WebBookingAttribution(landing);
  }

  static const _channel = MethodChannel('pezvo/install_referrer');
  static Future<void>? _pending;
  static Future<void> initialize() =>
      _pending ??= _capture().whenComplete(() => _pending = null);

  // Checkout must not wait on Play services or a reporting network retry.
  static Future<String?> reportedInstallationId() async {
    if (kIsWeb) return _web?.reportedId;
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

  static Future<void>? _reporting;

  /// Sends the install signals to the signed-in account once (any later call
  /// is a no-op). Never throws; retried on the next launch if it fails.
  static Future<void> reportToAccountOnce(Dio dio) =>
      _reporting ??= _report(dio).whenComplete(() => _reporting = null);

  static Future<void> _report(Dio dio) async {
    if (kIsWeb) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool('install_attr_sent_v1') == true) return;
      final platform = switch (defaultTargetPlatform) {
        TargetPlatform.android => 'android',
        TargetPlatform.iOS => 'ios',
        _ => '',
      };
      if (platform == 'android') await initialize();
      final body = installAttributionBody(
        platform: platform,
        rawReferrer:
            prefs.getString('install_referrer_raw_v1') ??
            prefs.getString('install_campaign_v1'),
      );
      if (body == null) return;
      await dio
          .post('/api/users/me/attribution', data: body)
          .timeout(const Duration(seconds: 10));
      await prefs.setBool('install_attr_sent_v1', true);
    } catch (_) {
      /* Attribution must never get in the customer's way. */
    }
  }

  static Future<void> _capture() async {
    if (kIsWeb) {
      await _web?.register((payload) async {
        final dio = Dio(
          BaseOptions(
            baseUrl: ApiConstants.baseUrl,
            connectTimeout: const Duration(seconds: 5),
            receiveTimeout: const Duration(seconds: 5),
          ),
        );
        try {
          final response = await dio.post('/api/leads/install', data: payload);
          if (response.data is! Map || response.data['success'] != true) {
            throw StateError('Campaign was not registered');
          }
        } finally {
          dio.close();
        }
      });
      return;
    }
    if (defaultTargetPlatform != TargetPlatform.android) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      // Only successful reads are cached; unavailable Play services retry next launch.
      if (!prefs.containsKey('install_campaign_v1')) {
        final raw = await _channel
            .invokeMethod<String>('read')
            .timeout(const Duration(seconds: 5));
        if (raw == null) return;
        await prefs.setString('install_campaign_v1', sanitizeCampaign(raw));
        // Kept (truncated) for the account-level attribution report.
        await prefs.setString(
          'install_referrer_raw_v1',
          raw.length > 500 ? raw.substring(0, 500) : raw,
        );
      }
      if (prefs.getBool('install_reported_v1') == true) return;
      var id = prefs.getString('install_id_v1');
      if (id == null) {
        id = _newInstallationId();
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
