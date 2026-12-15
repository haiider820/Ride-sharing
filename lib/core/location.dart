import 'dart:async';

import 'package:geolocator/geolocator.dart';

/// Bounded "where am I" lookup.
///
/// A first GPS fix can take a long time (indoors, cold start), and every
/// caller awaits this before it can show anything - an unbounded wait made
/// the map picker and the post form look frozen. After [timeout] this falls
/// back to the last known fix instead. A null result means "no position
/// available right now"; the caller shows a friendly message and the user
/// can still move the pin by hand.
Future<Position?> currentPosition({
  Duration timeout = const Duration(seconds: 12),
  LocationAccuracy accuracy = LocationAccuracy.high,
}) async {
  try {
    if (!await Geolocator.isLocationServiceEnabled()) return null;
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      return null;
    }
    return await Geolocator.getCurrentPosition(
      locationSettings: LocationSettings(
        accuracy: accuracy,
        timeLimit: timeout,
      ),
    );
  } catch (_) {
    // Timeout or a transient platform error: a stale fix is still useful.
    try {
      return await Geolocator.getLastKnownPosition();
    } catch (_) {
      return null;
    }
  }
}
