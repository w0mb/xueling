import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:ui' show PlatformDispatcher;

import 'package:shared_preferences/shared_preferences.dart';

Future<String?> detectCountry() async {
  const endpoint = String.fromEnvironment('GEO_COUNTRY_URL');
  if (endpoint.isEmpty) return null;
  final uri = Uri.tryParse(endpoint);
  if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) return null;
  final client = HttpClient();

  Future<String?> lookup() async {
    final request = await client.getUrl(uri);
    request.followRedirects = false;
    request.headers.set(
      'Accept-Language',
      PlatformDispatcher.instance.locale.toLanguageTag(),
    );
    final response = await request.close();
    if (response.statusCode != 200) return null;
    final data = jsonDecode(await response.transform(utf8.decoder).join());
    if (data is! Map) return null;
    final code = data['country_code'];
    return code is String && RegExp(r'^[A-Za-z]{2}$').hasMatch(code)
        ? code.toUpperCase()
        : null;
  }

  try {
    return await lookup().timeout(const Duration(milliseconds: 1200));
  } on Exception {
    return null;
  } finally {
    client.close(force: true);
  }
}

typedef Json = Map<String, dynamic>;

class ApiFailure implements Exception {
  final String code;
  const ApiFailure(this.code);
}

class LodgingApi {
  static const base = String.fromEnvironment(
    'LISTING_API_URL',
    defaultValue: 'http://127.0.0.1:8731',
  );

  final SharedPreferences prefs;
  final String Function() currentLanguage;
  LodgingApi(this.prefs, this.currentLanguage);

  late final Future<String> _key = _deviceKey();

  Future<String> _deviceKey() async {
    final existing = prefs.getString('lodgingDeviceKey');
    if (existing != null) return existing;
    final random = Random.secure();
    final key = List.generate(
      32,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    if (!await prefs.setString('lodgingDeviceKey', key)) {
      throw const ApiFailure('storage');
    }
    return key;
  }

  Future<dynamic> _request(
    String path, {
    String method = 'GET',
    Json? data,
  }) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final uri = Uri.parse('$base$path');
      if (uri.scheme != 'https' &&
          !const ['127.0.0.1', 'localhost', '10.0.2.2'].contains(uri.host)) {
        throw const ApiFailure('insecure');
      }
      final request = await client.openUrl(method, uri);
      request.followRedirects = false;
      final device = PlatformDispatcher.instance.locale;
      request.headers.set('Accept-Language', currentLanguage());
      if (device.countryCode != null) {
        request.headers.set('X-Device-Region', device.countryCode!);
      }
      request.headers.set(
        HttpHeaders.authorizationHeader,
        'Bearer ${await _key}',
      );
      if (data != null) {
        request.headers.contentType = ContentType.json;
        request.add(utf8.encode(jsonEncode(data)));
      }
      final response = await request.close().timeout(
        const Duration(seconds: 12),
      );
      final body = jsonDecode(
        await response
            .transform(utf8.decoder)
            .join()
            .timeout(const Duration(seconds: 10)),
      );
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw ApiFailure(body['detail'] is String ? body['detail'] : 'invalid');
      }
      return body;
    } finally {
      client.close(force: true);
    }
  }

  Future<List<Json>> fetch(String path) async =>
      (await _request(path) as List).cast<Json>();

  Future<void> publish(Json data) async {
    await _request('/listings', method: 'POST', data: data);
  }

  Future<void> book(int id, Json data) async {
    await _request('/listings/$id/bookings', method: 'POST', data: data);
  }

  Future<void> decide(int id, String status) async {
    await _request('/bookings/$id', method: 'PATCH', data: {'status': status});
  }
}
