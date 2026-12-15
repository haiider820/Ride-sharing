import 'dart:typed_data';

import '../core/api_certificate.dart';
import '../providers.dart';

/// Loads an uploaded avatar through the pinned HTTPS client (dart:io does
/// not use the Android trust config, so the pin lives in api_certificate).
/// Results are cached per path for the lifetime of the app.
final Map<String, Future<Uint8List?>> _photoCache = {};

Future<Uint8List?> loadUserPhoto(String path, {String? token}) {
  final key = token == null ? path : '$path|$token';
  return _photoCache.putIfAbsent(key, () async {
    try {
      final client = pinnedHttpClient();
      final response = await client
          .get(
            Uri.parse('$apiBaseUrl$path'),
            headers: token == null
                ? null
                : {'Authorization': 'Bearer $token'},
          )
          .timeout(const Duration(seconds: 15));
      client.close();
      if (response.statusCode == 200) return response.bodyBytes;
    } catch (_) {
      // Offline or bad response: fall back to initials.
    }
    return null;
  });
}

/// Driver documents are private: the owner/admin token is required, so
/// they cannot be loaded through the public avatar cache.
Future<Uint8List?> loadUserDocument(String path, {String? token}) {
  final key = 'doc:$path|${token ?? ''}';
  return _photoCache.putIfAbsent(key, () async {
    try {
      final client = pinnedHttpClient();
      final response = await client
          .get(
            Uri.parse('$apiBaseUrl$path'),
            headers: token == null
                ? null
                : {'Authorization': 'Bearer $token'},
          )
          .timeout(const Duration(seconds: 20));
      client.close();
      if (response.statusCode == 200) return response.bodyBytes;
    } catch (_) {
      // The viewer shows a retry state.
    }
    return null;
  });
}
