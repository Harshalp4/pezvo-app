import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:geocoding/geocoding.dart';

/// Address for a map point. Phones use the platform geocoder; the web
/// (where the geocoding plugin isn't available) and any platform failure
/// fall back to OpenStreetMap Nominatim (free, no key, CORS-enabled).
Future<List<Placemark>> reversePlacemarks(double lat, double lon) async {
  if (!kIsWeb) {
    try {
      final p = await placemarkFromCoordinates(lat, lon);
      if (p.isNotEmpty) return p;
    } catch (e) {
      debugPrint('Platform reverse geocode failed, trying OSM: $e');
    }
  }
  final osm = await _osmReverse(lat, lon);
  return osm == null ? const [] : [osm];
}

Future<Placemark?> _osmReverse(double lat, double lon) async {
  try {
    final res = await Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 6),
        receiveTimeout: const Duration(seconds: 6),
      ),
    ).get<Map<String, dynamic>>(
      'https://nominatim.openstreetmap.org/reverse',
      queryParameters: {
        'format': 'jsonv2',
        'lat': lat,
        'lon': lon,
        'addressdetails': 1,
        'accept-language': 'en',
      },
    );
    final a = (res.data?['address'] as Map?)?.cast<String, dynamic>();
    if (a == null) return null;
    String? s(List<String> keys) {
      for (final k in keys) {
        final v = a[k];
        if (v is String && v.trim().isNotEmpty) return v.trim();
      }
      return null;
    }

    return Placemark(
      name: res.data?['name'] as String?,
      subThoroughfare: s(['house_number']),
      thoroughfare: s(['road', 'pedestrian', 'residential']),
      subLocality: s(['neighbourhood', 'suburb', 'quarter', 'hamlet']),
      locality: s([
        'city',
        'town',
        'village',
        'municipality',
        'state_district',
      ]),
      subAdministrativeArea: s(['state_district', 'county']),
      administrativeArea: s(['state']),
      postalCode: s(['postcode']),
      country: s(['country']),
      isoCountryCode: (a['country_code'] as String?)?.toUpperCase(),
    );
  } catch (e) {
    debugPrint('OSM reverse geocode failed: $e');
    return null;
  }
}
