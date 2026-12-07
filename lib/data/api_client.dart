import 'dart:convert';

import 'package:http/http.dart' as http;

import 'session_store.dart';

/// Thrown for API errors. [statusCode] lets the UI distinguish the
/// profile gate (403) and rate limits (429) from generic failures.
class ApiException implements Exception {
  ApiException(this.statusCode, this.message);

  final int statusCode;
  final String message;

  @override
  String toString() => message;

  bool get isProfileGate => statusCode == 403;
  bool get isRateLimited => statusCode == 429;
}

/// Minimal HTTP client for the CO-Ride FastAPI backend. Adds the JWT
/// access token, refreshes it once on a 401, and decodes errors.
class ApiClient {
  ApiClient({
    required this.baseUrl,
    required this.session,
    http.Client? httpClient,
  }) : _http = httpClient ?? http.Client();

  final String baseUrl;
  final SessionStore session;
  final http.Client _http;

  Uri _uri(String path, [Map<String, String>? query]) {
    final base = baseUrl.endsWith('/') ? baseUrl.substring(0, baseUrl.length - 1) : baseUrl;
    return Uri.parse('$base$path').replace(
      queryParameters: query == null || query.isEmpty ? null : query,
    );
  }

  Future<Map<String, String>> _headers({bool auth = true}) async {
    final headers = <String, String>{'Content-Type': 'application/json'};
    if (auth) {
      final token = await session.readAccessToken();
      if (token != null) headers['Authorization'] = 'Bearer $token';
    }
    return headers;
  }

  Future<http.Response> _send(
    String method,
    String path, {
    Map<String, String>? query,
    Object? body,
    bool auth = true,
    bool retry = true,
  }) async {
    final request = http.Request(method, _uri(path, query))
      ..headers.addAll(await _headers(auth: auth));
    if (body != null) request.body = jsonEncode(body);
    final streamed = await _http.send(request);
    var response = await http.Response.fromStream(streamed);
    if (response.statusCode == 401 && auth && retry) {
      if (await _refresh()) {
        return _send(method, path, query: query, body: body, auth: auth, retry: false);
      }
    }
    return response;
  }

  Future<bool> _refresh() async {
    final refreshToken = await session.readRefreshToken();
    if (refreshToken == null) return false;
    try {
      final response = await _http.post(
        _uri('/auth/refresh'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'refresh_token': refreshToken}),
      );
      if (response.statusCode != 200) return false;
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      await session.saveApiTokens(
        accessToken: data['access_token'] as String,
        refreshToken: data['refresh_token'] as String,
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  dynamic _decode(http.Response response) {
    if (response.statusCode >= 200 && response.statusCode < 300) {
      if (response.body.isEmpty) return null;
      return jsonDecode(response.body);
    }
    String message = 'Request failed (${response.statusCode}).';
    try {
      final data = jsonDecode(response.body);
      if (data is Map<String, dynamic>) {
        final detail = data['detail'];
        if (detail is String) message = detail;
        if (detail is List && detail.isNotEmpty) {
          message = detail.first['msg']?.toString() ?? message;
        }
      }
    } catch (_) {}
    throw ApiException(response.statusCode, message);
  }

  Future<dynamic> get(String path, {Map<String, String>? query}) async {
    return _decode(await _send('GET', path, query: query));
  }

  Future<dynamic> post(String path, {Object? body, bool auth = true}) async {
    return _decode(await _send('POST', path, body: body, auth: auth));
  }

  Future<dynamic> patch(String path, {Object? body}) async {
    return _decode(await _send('PATCH', path, body: body));
  }

  Future<dynamic> delete(String path) async {
    return _decode(await _send('DELETE', path));
  }
}
