import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pezvo_app/core/constants/api_constants.dart';
import 'package:pezvo_app/features/auth/data/auth_remote_datasource.dart';

void main() {
  test('updateFcmToken sends the API token field', () async {
    final dio = Dio();
    late RequestOptions capturedRequest;
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          capturedRequest = options;
          handler.resolve(
            Response<void>(requestOptions: options, statusCode: 200),
          );
        },
      ),
    );

    await AuthRemoteDatasource(dio).updateFcmToken('device-token');

    expect(capturedRequest.method, 'PATCH');
    expect(capturedRequest.path, ApiConstants.fcmToken);
    expect(capturedRequest.data, {'token': 'device-token'});
  });
}
