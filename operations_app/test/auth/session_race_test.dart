import 'dart:convert';

import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pezvo_operations/core/constants/api_constants.dart';
import 'package:pezvo_operations/core/network/dio_client.dart';
import 'package:pezvo_operations/core/storage/auth_token_storage.dart';
import 'package:pezvo_operations/features/auth/data/auth_repository.dart';
import 'package:pezvo_operations/features/auth/presentation/providers/auth_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Answers requests with [respond]; records what was sent.
/// Server logout that hangs until [done] completes.
class _SlowLogoutRepo extends AuthRepository {
  final done = Completer<void>();
  String? sentToken;
  _SlowLogoutRepo() : super(DioClient());

  @override
  Future<void> logoutOnServer(String? token) async {
    sentToken = token;
    await done.future;
  }
}

class _Adapter implements HttpClientAdapter {
  final Future<(int, Map<String, dynamic>)> Function(RequestOptions o) respond;
  final sent = <RequestOptions>[];
  _Adapter(this.respond);

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    sent.add(options);
    final (status, body) = await respond(options);
    return ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

String? _auth(RequestOptions o) => o.headers['Authorization'] as String?;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late int expired;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({
      ApiConstants.jwtTokenKey: 'old-access',
      ApiConstants.refreshTokenKey: 'old-refresh',
    });
    expired = 0;
    DioClient.onSessionExpired = () => expired++;
  });
  tearDown(() => DioClient.onSessionExpired = null);

  DioClient client(_Adapter a) {
    final c = DioClient();
    c.dio.options.baseUrl = 'http://test';
    c.dio.httpClientAdapter = a;
    return c;
  }

  test('a 401 for the old session does not log out the new user', () async {
    final a = _Adapter((o) async {
      if (_auth(o) == 'Bearer old-access') {
        // The old user logged out and a new one signed in meanwhile.
        await AuthTokenStorage.write('new-access');
        await AuthTokenStorage.writeRefreshToken('new-refresh');
        return (401, <String, dynamic>{'message': 'expired'});
      }
      return (200, <String, dynamic>{'ok': true});
    });
    final r = await client(a).get('/api/x');
    expect(r.statusCode, 200);
    expect(_auth(a.sent.last), 'Bearer new-access');
    expect(a.sent.where((o) => o.path == ApiConstants.authRefresh), isEmpty);
    expect(await AuthTokenStorage.read(), 'new-access');
    expect(await AuthTokenStorage.readRefreshToken(), 'new-refresh');
    expect(expired, 0);
  });

  test('a 401 with no current session does nothing', () async {
    final a = _Adapter((o) async {
      await AuthTokenStorage.clear(); // logged out while in flight
      return (401, <String, dynamic>{});
    });
    await expectLater(client(a).get('/api/x'), throwsA(isA<DioException>()));
    expect(expired, 0);
  });

  test('failed refresh of the current session still logs out', () async {
    final a = _Adapter((o) async {
      if (o.path == ApiConstants.authRefresh) {
        return (401, <String, dynamic>{});
      }
      return (401, <String, dynamic>{});
    });
    await expectLater(client(a).get('/api/x'), throwsA(isA<DioException>()));
    expect(await AuthTokenStorage.read(), isNull);
    expect(expired, 1);
  });

  test('refresh finishing after a new login keeps the new tokens', () async {
    final a = _Adapter((o) async {
      if (o.path == ApiConstants.authRefresh) {
        await AuthTokenStorage.write('new-access');
        return (
          200,
          <String, dynamic>{
            'data': {'accessToken': 'old-refreshed', 'refreshToken': 'r2'},
          },
        );
      }
      return (401, <String, dynamic>{});
    });
    await expectLater(client(a).get('/api/x'), throwsA(isA<DioException>()));
    expect(await AuthTokenStorage.read(), 'new-access');
    expect(expired, 0);
  });

  test('refresh then replay works for the current session', () async {
    final a = _Adapter((o) async {
      if (o.path == ApiConstants.authRefresh) {
        return (
          200,
          <String, dynamic>{
            'data': {'accessToken': 'fresh', 'refreshToken': 'r2'},
          },
        );
      }
      return _auth(o) == 'Bearer fresh'
          ? (200, <String, dynamic>{'ok': true})
          : (401, <String, dynamic>{});
    });
    final r = await client(a).get('/api/x');
    expect(r.statusCode, 200);
    expect(await AuthTokenStorage.read(), 'fresh');
    expect(await AuthTokenStorage.readRefreshToken(), 'r2');
  });

  test('server logout uses the old token and leaves storage alone', () async {
    final a = _Adapter((o) async => (401, <String, dynamic>{}));
    final repo = AuthRepository(client(a));
    // Local session already cleared and a new user signed in.
    await AuthTokenStorage.write('new-access');
    await repo.logoutOnServer('old-access');
    expect(a.sent.single.path, ApiConstants.authLogout);
    expect(_auth(a.sent.single), 'Bearer old-access');
    expect(await AuthTokenStorage.read(), 'new-access');
    expect(expired, 0);

    await repo.logoutOnServer(null); // nothing to revoke: no request
    expect(a.sent, hasLength(1));
  });

  test('logout clears local tokens at once, revokes with the old one', () async {
    // The rider notifier (reset on logout) creates an audio player.
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    for (final ch in [
      'xyz.luan/audioplayers',
      'xyz.luan/audioplayers.global',
    ]) {
      messenger.setMockMethodCallHandler(MethodChannel(ch), (_) async => null);
      addTearDown(
        () => messenger.setMockMethodCallHandler(MethodChannel(ch), null),
      );
    }
    final repo = _SlowLogoutRepo();
    final c = ProviderContainer(
      overrides: [authRepositoryProvider.overrideWithValue(repo)],
    );
    addTearDown(c.dispose);
    await c.read(authProvider.notifier).logout();
    // Returned while the server call is still pending.
    expect(repo.done.isCompleted, isFalse);
    expect(repo.sentToken, 'old-access');
    expect(await AuthTokenStorage.read(), isNull);
    expect(c.read(authProvider).isAuthenticated, isFalse);

    // New user signs in; the old logout finishing later changes nothing.
    await AuthTokenStorage.write('new-access');
    repo.done.complete();
    await Future<void>.delayed(Duration.zero);
    expect(await AuthTokenStorage.read(), 'new-access');
  });
}
