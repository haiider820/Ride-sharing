import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

/// Road distance between two points from a public OSRM server (open
/// source, no key). Null when the router cannot be reached - callers keep
/// whatever the user typed.
Future<double?> roadDistanceKm(LatLng from, LatLng to) async {
  final path =
      '/route/v1/driving/${from.longitude},${from.latitude};${to.longitude},${to.latitude}';
  for (final host in ['router.project-osrm.org', 'routing.openstreetmap.de']) {
    try {
      final uri = Uri.https(host, path, {'overview': 'false'});
      final res = await http.get(uri).timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) continue;
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      final routes = data['routes'] as List?;
      if (routes == null || routes.isEmpty) continue;
      final metres = (routes.first as Map)['distance'] as num?;
      if (metres == null || metres <= 0) continue;
      return double.parse((metres / 1000).toStringAsFixed(1));
    } catch (_) {
      // Try the next router.
    }
  }
  return null;
}
