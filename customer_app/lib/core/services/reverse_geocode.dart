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

/// Map tiles for the small address maps. Default: OpenStreetMap's own tiles
/// (free, no key; fine for low traffic with our app's user agent). CARTO
/// stopped serving keyless tiles ("API KEY REQUIRED"). Admin → Settings →
/// Integrations can point the app at a keyed provider (MapTiler, Stadia…)
/// with no app release: `map_tile_url` + `map_tile_attribution`.
const defaultMapTileUrl = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
const defaultMapAttribution = '© OpenStreetMap contributors';

class MapTiles {
  final String url;
  final String attribution;
  final List<String> subdomains;
  const MapTiles(this.url, this.attribution, this.subdomains);

  /// Retina tiles only when the provider has an {r} slot (else 4× requests).
  bool get supportsRetina => url.contains('{r}');
}

/// Server value if it is a usable https tile template, else the default.
MapTiles mapTilesFrom(String? url, String? attribution) {
  final u = (url ?? '').trim();
  final ok =
      u.startsWith('https://') &&
      u.contains('{z}') &&
      u.contains('{x}') &&
      u.contains('{y}');
  if (!ok) return const MapTiles(defaultMapTileUrl, defaultMapAttribution, []);
  final a = (attribution ?? '').trim();
  return MapTiles(
    u,
    a.isEmpty ? defaultMapAttribution : a,
    u.contains('{s}') ? const ['a', 'b', 'c'] : const [],
  );
}

/// One address read from a map point, split the same way as the address form,
/// so the text on the map and the filled fields always match.
class PointAddress {
  final String line1; // house no. + street / building
  final String line2; // area / sector
  final String city;
  final String state;
  final String pincode;
  const PointAddress({
    required this.line1,
    required this.line2,
    required this.city,
    required this.state,
    required this.pincode,
  });

  /// The text shown on the map: exactly what goes into the form.
  String get summary =>
      [line1, line2, city, pincode].where((s) => s.isNotEmpty).join(', ');

  bool get isEmpty => summary.isEmpty;
}

PointAddress pointAddressFrom(Placemark p) {
  String v(String? s) => (s ?? '').trim();
  final number = v(p.subThoroughfare);
  final street = v(p.thoroughfare);
  final name = v(p.name);
  // Android often returns a plus code ("8X7F+3M") or the street again as name.
  final useName =
      name.isNotEmpty &&
      !name.contains('+') &&
      name != number &&
      name != street &&
      name != v(p.subLocality) &&
      name != v(p.locality);
  final line1 = [
    if (useName) name,
    number,
    street,
  ].where((s) => s.isNotEmpty).join(', ');
  final area = v(p.subLocality);
  final city =
      v(p.locality).isNotEmpty ? v(p.locality) : v(p.subAdministrativeArea);
  return PointAddress(
    line1: line1,
    line2: area == city ? '' : area,
    city: city,
    state: v(p.administrativeArea),
    pincode: v(p.postalCode).replaceAll(' ', ''),
  );
}

/// Reverse-geocodes a point into form-shaped address parts (null if unknown).
Future<PointAddress?> pointAddress(double lat, double lon) async {
  final p = await reversePlacemarks(lat, lon);
  if (p.isEmpty) return null;
  final a = pointAddressFrom(p.first);
  return a.isEmpty ? null : a;
}
