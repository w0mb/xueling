import 'dart:convert';
import 'dart:io';
import 'dart:ui' show PlatformDispatcher;

import 'session.dart';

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

class LodgingApi {
  final Session session;
  final String Function() currentLanguage;
  LodgingApi(this.session, this.currentLanguage);

  Future<dynamic> _request(String path, {String method = 'GET', Json? data}) {
    final region = PlatformDispatcher.instance.locale.countryCode;
    return session.request(
      path,
      method: method,
      data: data,
      headers: {
        'Accept-Language': currentLanguage(),
        'X-Device-Region': ?region,
      },
    );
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
