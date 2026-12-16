import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_appauth/flutter_appauth.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:google_sign_in/google_sign_in.dart';

class ApiFailure implements Exception {
  final String code;
  const ApiFailure(this.code);
}

class Session extends ChangeNotifier {
  static const base = String.fromEnvironment(
    'LISTING_API_URL',
    defaultValue: 'http://127.0.0.1:8731/api/v1',
  );
  static const issuer = String.fromEnvironment(
    'OIDC_ISSUER',
    defaultValue: 'http://localhost:18732/realms/xueling',
  );
  static const clientId = 'mobile-app';
  static const callback = 'com.xueling.app:/oauth/callback';
  static const storageKey = 'session:$issuer:$base';
  final FlutterAppAuth auth;
  final FlutterSecureStorage storage;
  final Dio http;
  Session({
    this.auth = const FlutterAppAuth(),
    this.storage = const FlutterSecureStorage(),
    Dio? client,
  }) : http =
           client ??
           Dio(
             BaseOptions(
               followRedirects: false,
               connectTimeout: const Duration(seconds: 6),
               sendTimeout: const Duration(seconds: 12),
               receiveTimeout: const Duration(seconds: 12),
             ),
           );

  String? _access, _refresh, _id;
  DateTime? _expires;
  Future<String>? _refreshing;
  bool get signedIn => _access != null;
  bool busy = false;
  String? message;
  Future<void>? _googleInit;

  bool get _local => Uri.parse(issuer).scheme == 'http';
  void _checkEndpoints() {
    for (final url in [base, issuer]) {
      final uri = Uri.parse(url);
      if (uri.scheme == 'https' && uri.host.isNotEmpty) continue;
      if (kDebugMode &&
          uri.scheme == 'http' &&
          const [
            'localhost',
            '127.0.0.1',
            '10.0.2.2',
            '192.168.115.240',
          ].contains(uri.host)) {
        continue;
      }
      throw const ApiFailure('insecure');
    }
  }

  Future<void> restore() async {
    try {
      _checkEndpoints();
      final value = await storage.read(key: storageKey);
      if (value == null) return;
      final data = jsonDecode(value);
      _expires = DateTime.parse(data['expires']);
      _refresh = data['refresh'];
      _id = data['id'];
      _access = data['access'] as String;
    } catch (_) {
      message = 'authFailed';
    }
  }

  Future<void> _save(
    String access,
    String? refresh,
    String? id,
    DateTime expires,
  ) async {
    await storage.write(
      key: storageKey,
      value: jsonEncode({
        'access': access,
        'refresh': refresh,
        'id': id,
        'expires': expires.toIso8601String(),
      }),
    );
    _access = access;
    _refresh = refresh;
    _expires = expires;
    _id = id;
  }

  Future<void> _clear(String? reason) async {
    _access = null;
    _id = null;
    _refresh = null;
    _expires = null;
    message = reason;
    try {
      await storage.delete(key: storageKey);
    } catch (_) {
      message = 'storage';
    }
    notifyListeners();
  }

  Future<void> loginWithEmail(
    String email,
    String password, {
    required bool register,
  }) => _authenticate(
    () => _exchange(register ? 'register' : 'login', {
      'email': email.trim(),
      'password': password,
    }),
  );

  Future<void> loginWithGoogle() => _authenticate(() async {
    final config = await http.get<Map<String, dynamic>>('$base/auth/config');
    final id = config.data?['google_client_id'];
    if (id is! String || id.isEmpty) throw const ApiFailure('googleMissing');
    final google = GoogleSignIn.instance;
    try {
      await (_googleInit ??= google.initialize(serverClientId: id));
    } catch (_) {
      _googleInit = null;
      rethrow;
    }
    final account = await google.authenticate();
    final token = account.authentication.idToken;
    if (token == null) throw const ApiFailure('authFailed');
    await _exchange('google', {'id_token': token});
  });

  Future<void> _exchange(String path, Map<String, String> body) async {
    final result = await http.post<Map<String, dynamic>>(
      '$base/auth/$path',
      data: body,
    );
    final data = result.data!;
    await _save(
      data['access_token'] as String,
      data['refresh_token'] as String,
      null,
      DateTime.now().add(Duration(seconds: data['expires_in'] as int)),
    );
  }

  Future<void> _authenticate(Future<void> Function() action) async {
    if (busy || signedIn) return;
    busy = true;
    message = null;
    notifyListeners();
    try {
      _checkEndpoints();
      await action();
    } on FlutterAppAuthUserCancelledException {
      message = null;
    } on GoogleSignInException catch (e) {
      message = e.code == GoogleSignInExceptionCode.canceled
          ? null
          : 'authFailed';
    } on ApiFailure catch (e) {
      message = e.code;
    } on DioException catch (e) {
      final body = e.response?.data;
      final code = body is Map ? body['code'] : null;
      message = switch (code) {
        'invalid_credentials' => 'wrongPassword',
        'email_taken' => 'emailTaken',
        'account_blocked' => 'blocked',
        'google_not_configured' => 'googleMissing',
        'invalid_input' => 'invalid',
        'invalid_session' => 'authFailed',
        _ => e.response?.statusCode == 429 ? 'tooMany' : 'offline',
      };
    } catch (_) {
      message = 'authFailed';
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<void> login() => _authenticate(() async {
    final random = Random.secure();
    final nonce = base64Url
        .encode(List.generate(32, (_) => random.nextInt(256)))
        .replaceAll('=', '');
    final result = await auth.authorizeAndExchangeCode(
      AuthorizationTokenRequest(
        clientId,
        callback,
        issuer: issuer,
        scopes: ['openid'],
        nonce: nonce,
        promptValues: ['login'],
        allowInsecureConnections: _local,
      ),
    );
    final access = result.accessToken;
    if (access == null ||
        access.isEmpty ||
        result.idToken == null ||
        result.accessTokenExpirationDateTime == null) {
      throw const ApiFailure('authFailed');
    }
    await http.post('$base/auth/session', options: _bearer(access));
    await _save(
      access,
      result.refreshToken,
      result.idToken,
      result.accessTokenExpirationDateTime!,
    );
  });

  Options _bearer(String access) =>
      Options(headers: {'Authorization': 'Bearer $access'});

  Future<String> _renew() async {
    if (_refresh == null) {
      await _clear('sessionExpired');
      throw const ApiFailure('invalid_session');
    }
    try {
      final response = _id == null
          ? await http.post<Map<String, dynamic>>(
              '$base/auth/refresh',
              data: {'refresh_token': _refresh},
            )
          : await http.post<Map<String, dynamic>>(
              '$issuer/protocol/openid-connect/token',
              data: {
                'grant_type': 'refresh_token',
                'client_id': clientId,
                'refresh_token': _refresh,
              },
              options: Options(contentType: Headers.formUrlEncodedContentType),
            );
      final data = response.data!;
      final expires = DateTime.now().add(Duration(seconds: data['expires_in']));
      await _save(
        data['access_token'],
        data['refresh_token'] ?? _refresh,
        data['id_token'] ?? _id,
        expires,
      );
      return _access!;
    } on DioException catch (e) {
      if (const [400, 401, 403].contains(e.response?.statusCode)) {
        await _clear(
          e.response?.statusCode == 403 ? 'blocked' : 'sessionExpired',
        );
        throw const ApiFailure('invalid_session');
      }
      rethrow;
    }
  }

  Future<String> _token() async {
    if (!signedIn) throw const ApiFailure('invalid_session');
    if (_expires!.isAfter(DateTime.now().add(const Duration(seconds: 30)))) {
      return _access!;
    }
    return _refreshing ??= _renew().whenComplete(() => _refreshing = null);
  }

  Future<WebSocket> openChat(int bookingId) async {
    _checkEndpoints();
    final uri = Uri.parse('$base/bookings/$bookingId/chat');
    final access = await _token();
    final socket = await WebSocket.connect(
      uri.replace(scheme: uri.scheme == 'https' ? 'wss' : 'ws').toString(),
      headers: {'Authorization': 'Bearer $access'},
    );
    socket.pingInterval = const Duration(seconds: 20);
    return socket;
  }

  Future<dynamic> request(
    String path, {
    required String method,
    required Map<String, String> headers,
    Object? data,
  }) async {
    if (busy) throw const ApiFailure('invalid_session');
    final access = await _token();
    final options = _bearer(access)..method = method;
    options.headers!.addAll(headers);
    try {
      return (await http.request(
        '$base$path',
        options: options,
        data: data,
      )).data;
    } on DioException catch (e) {
      final body = e.response?.data;
      final code = body is Map ? body['code'] ?? body['detail'] : null;
      if (_access == access &&
          (e.response?.statusCode == 401 || code == 'account_blocked')) {
        await _clear(code == 'account_blocked' ? 'blocked' : 'sessionExpired');
      }
      throw ApiFailure(code is String ? code : 'offline');
    }
  }

  Future<void> logout() async {
    if (busy || !signedIn) return;
    busy = true;
    notifyListeners();
    String? warning;
    final id = _id;
    try {
      await http.delete('$base/auth/session', options: _bearer(await _token()));
    } catch (_) {
      warning = 'logoutIncomplete';
    }
    try {
      if (id != null) {
        await auth.endSession(
          EndSessionRequest(
            issuer: issuer,
            idTokenHint: id,
            postLogoutRedirectUrl: callback,
            allowInsecureConnections: _local,
          ),
        );
      }
    } catch (_) {
      warning = 'logoutIncomplete';
    } finally {
      busy = false;
      await _clear(warning);
    }
  }
}
