import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../core/api_certificate.dart';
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

/// Minimal HTTP client for the CO-Ride CO-Ride API. Adds the JWT
/// access token, refreshes it once on a 401, and decodes errors.
class ApiClient {
  ApiClient({
    required this.baseUrl,
    required this.session,
    http.Client? httpClient,
  }) : _http = httpClient ?? pinnedHttpClient();

  final String baseUrl;
  final SessionStore session;
  final http.Client _http;

  /// The one in-flight token refresh, shared by every concurrent 401.
  /// Without this, parallel requests each rotate the refresh token and
  /// the losers fail with spurious 401s (and, with server-side reuse
  /// detection, could look like token theft).
  Future<bool>? _refreshInFlight;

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
    final streamed = await _http
        .send(request)
        .timeout(const Duration(seconds: 20));
    var response = await http.Response.fromStream(streamed);
    if (response.statusCode == 401 && auth && retry) {
      if (await _refresh()) {
        return _send(method, path, query: query, body: body, auth: auth, retry: false);
      }
    }
    return response;
  }

  Future<bool> _refresh() {
    final inFlight = _refreshInFlight;
    if (inFlight != null) return inFlight;
    final future = _doRefresh();
    _refreshInFlight = future;
    future.whenComplete(() {
      if (identical(_refreshInFlight, future)) _refreshInFlight = null;
    });
    return future;
  }

  Future<bool> _doRefresh() async {
    final refreshToken = await session.readRefreshToken();
    if (refreshToken == null) return false;
    try {
      final response = await _http
          .post(
            _uri('/auth/refresh.php'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'refresh_token': refreshToken}),
          )
          .timeout(const Duration(seconds: 20));
      if (response.statusCode != 200) return false;
      final decoded = jsonDecode(response.body);
      final data = decoded is Map<String, dynamic> && decoded['ok'] == true
          ? decoded['data'] as Map<String, dynamic>
          : decoded as Map<String, dynamic>;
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
    Map<String, dynamic>? map;
    try {
      final decoded = response.body.isEmpty ? null : jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) map = decoded;
    } catch (_) {
      map = null;
    }
    if (response.statusCode >= 200 && response.statusCode < 300) {
      if (response.body.isEmpty) return null;
      // The CO-Ride API wraps every payload as {"ok": true, "data": ...}.
      if (map != null && map['ok'] == true) return map['data'];
      return map ?? jsonDecode(response.body);
    }
    var message = 'Request failed (${response.statusCode}).';
    final msg = map?['message'];
    if (msg is String && msg.isNotEmpty) message = msg;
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

  Future<dynamic> put(String path, {Object? body}) async {
    return _decode(await _send('PUT', path, body: body));
  }

  Future<dynamic> delete(String path) async {
    return _decode(await _send('DELETE', path));
  }

  /// Uploads a file as multipart form data with the extra [fields].
  ///
  /// [onProgress] reports bytes sent as a 0..1 fraction (the upload button
  /// fills with it). A 401 refreshes the token once and retries, exactly
  /// like the JSON requests.
  Future<dynamic> uploadFile(
    String path, {
    required String filePath,
    required String field,
    Map<String, String> fields = const {},
    void Function(double progress)? onProgress,
    bool retry = true,
  }) async {
    final request = _ProgressMultipartRequest(
      'POST',
      _uri(path),
      (sent, total) {
        if (total > 0) {
          onProgress?.call((sent / total).clamp(0.0, 1.0));
        }
      },
    )
      ..fields.addAll(fields)
      ..files.add(await http.MultipartFile.fromPath(field, filePath));
    final token = await session.readAccessToken();
    if (token != null) request.headers['Authorization'] = 'Bearer $token';
    final streamed =
        await _http.send(request).timeout(const Duration(seconds: 60));
    final response = await http.Response.fromStream(streamed);
    if (response.statusCode == 401 && retry && await _refresh()) {
      return uploadFile(
        path,
        filePath: filePath,
        field: field,
        fields: fields,
        onProgress: onProgress,
        retry: false,
      );
    }
    return _decode(response);
  }
}

/// Multipart request that reports how many bytes the HTTP client consumed.
class _ProgressMultipartRequest extends http.MultipartRequest {
  _ProgressMultipartRequest(super.method, super.url, this.onProgress);

  final void Function(int sent, int total) onProgress;

  @override
  http.ByteStream finalize() {
    final total = contentLength;
    var sent = 0;
    final source = super.finalize();
    return http.ByteStream(
      source.transform(
        StreamTransformer<List<int>, List<int>>.fromHandlers(
          handleData: (List<int> data, EventSink<List<int>> sink) {
            sent += data.length;
            onProgress(sent, total);
            sink.add(data);
          },
        ),
      ),
    );
  }
}
