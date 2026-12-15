import 'package:dio/dio.dart';
import 'package:flutter_appauth/flutter_appauth.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xueling/session.dart';
import 'package:xueling/lodging_api.dart';

class Browser extends FlutterAppAuth {
  bool ended = false;
  Duration lifetime = const Duration(minutes: 5);

  @override
  Future<AuthorizationTokenResponse> authorizeAndExchangeCode(
    AuthorizationTokenRequest request,
  ) async {
    expect(request.nonce, isNotEmpty);
    expect(request.clientSecret, isNull);
    return AuthorizationTokenResponse(
      'access',
      'refresh',
      DateTime.now().add(lifetime),
      'id',
      'Bearer',
      ['openid'],
      null,
      null,
    );
  }

  @override
  Future<EndSessionResponse> endSession(EndSessionRequest request) async {
    expect(request.idTokenHint, 'id');
    ended = true;
    return EndSessionResponse('state');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Browser browser;
  late Dio client;
  late Session session;
  late LodgingApi api;
  late List<RequestOptions> calls;
  late int status;
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    browser = Browser();
    client = Dio();
    calls = [];
    status = 200;
    client.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          calls.add(options);
          final response = Response<dynamic>(
            requestOptions: options,
            statusCode: status,
            data: options.uri.path.endsWith('/token')
                ? {
                    'access_token': 'renewed',
                    'refresh_token': 'rotated',
                    'expires_in': 300,
                  }
                : status == 403
                ? {'code': 'account_blocked'}
                : [],
          );
          if (status >= 400) {
            handler.reject(
              DioException.badResponse(
                statusCode: status,
                requestOptions: options,
                response: response,
              ),
            );
          } else {
            handler.resolve(response);
          }
        },
      ),
    );
    session = Session(auth: browser, client: client);
    api = LodgingApi(session, () => 'ru');
  });

  test(
    'Concurrent requests share one refresh and use the renewed access token',
    () async {
      browser.lifetime = Duration.zero;
      await session.login();
      await Future.wait([
        api.fetch('/listings'),
        api.fetch('/bookings?role=host'),
      ]);
      expect(calls.where((r) => r.uri.path.endsWith('/token')), hasLength(1));
      expect(calls.skip(2).map((r) => r.headers['Authorization']), [
        'Bearer renewed',
        'Bearer renewed',
      ]);
      expect(calls[1].headers.containsKey('Authorization'), isFalse);
    },
  );

  test(
    'Login opens a backend session, restores access and signs out of SSO',
    () async {
      await expectLater(api.fetch('/listings'), throwsA(isA<ApiFailure>()));
      expect(calls, isEmpty);
      await session.login();
      expect(session.signedIn, isTrue);
      expect(calls.single.method, 'POST');
      expect(calls.single.uri.path, '/api/v1/auth/session');
      final restored = Session(auth: browser, client: client);
      await restored.restore();
      await LodgingApi(restored, () => 'zh').fetch('/listings');
      expect(calls.last.headers['Accept-Language'], 'zh');
      await restored.logout();
      expect(calls.last.method, 'DELETE');
      expect(calls.last.uri.path, '/api/v1/auth/session');
      expect(
        calls.every((r) => r.headers['Authorization'] == 'Bearer access'),
        isTrue,
      );
      expect(browser.ended, isTrue);
      expect(await restored.storage.read(key: Session.storageKey), isNull);
    },
  );

  test('Blocked accounts and revoked sessions lose access; outages keep credentials', () async {
    for (final code in [503, 401, 403]) {
      status = 200;
      await session.login();
      status = code;
      await expectLater(api.fetch('/listings'), throwsA(isA<ApiFailure>()));
      expect(session.signedIn, code == 503);
    }
    expect(session.message, 'blocked');
  });
}
