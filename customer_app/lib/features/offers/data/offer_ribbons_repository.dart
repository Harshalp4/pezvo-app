import 'package:dio/dio.dart';

import '../../../core/constants/api_constants.dart';
import '../domain/offer_ribbon.dart';

class OfferRibbonsRepository {
  OfferRibbonsRepository(this._dio);
  final Dio _dio;

  /// Live ribbons for this user (or anonymous). Any failure → empty feed, so
  /// ribbons simply don't show.
  Future<OfferRibbonFeed> fetch() async {
    try {
      final res = await _dio.get(ApiConstants.offerRibbons);
      if (res.statusCode == 200) return OfferRibbonFeed.fromBody(res.data);
    } catch (_) {}
    return OfferRibbonFeed.empty;
  }
}
