// Security helpers: contact masking and client-side rate limits (the
// server-side enforcement outline lives in the PHP API — client
// limits alone are never the whole defence, they just make abuse
// expensive before it reaches the server).

// Mask a contact number so feeds and request lists never show it in
// full: 0301-2345678 -> 03xx-xxxx678. The full number is revealed only
// to the two parties of an ACCEPTED request (see RideRepository).
String maskPhone(String phone) {
  final digits = phone.replaceAll(RegExp(r'[^0-9]'), '');
  final local = digits.length == 12 && digits.startsWith('92')
      ? '0${digits.substring(2)}'
      : digits;
  if (local.length != 11) return '03xx-xxxxxxx';
  return '03xx-xxxx${local.substring(8)}';
}

/// Client-side rate limiter: N actions per rolling window. Used for
/// statuses (max 3/day) and join requests (max 5/hour). The demo
/// repository enforces these; the CO-Ride API must enforce them
/// server-side too .
class RateLimiter {
  RateLimiter({required this.maxActions, required this.window});

  final int maxActions;
  final Duration window;
  final List<DateTime> _stamps = [];

  bool tryTake([DateTime? now]) {
    final at = now ?? DateTime.now();
    _stamps.removeWhere((t) => at.difference(t) > window);
    if (_stamps.length >= maxActions) return false;
    _stamps.add(at);
    return true;
  }

  int get remainingInWindow {
    final at = DateTime.now();
    _stamps.removeWhere((t) => at.difference(t) > window);
    return maxActions - _stamps.length;
  }
}

/// Coarse geo: round coordinates to ~1 km (3 decimal places) before they
/// ever leave the device for a LIST query. Exact pickup points are never
/// stored on a status — they are exchanged in chat after acceptance.
({double lat, double lng}) coarseGeo(double lat, double lng) => (
      lat: double.parse(lat.toStringAsFixed(3)),
      lng: double.parse(lng.toStringAsFixed(3)),
    );
