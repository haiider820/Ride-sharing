import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../core/validation.dart';
import '../models/models.dart';
import 'repositories.dart';

/// Session storage: flutter_secure_storage ONLY. Session tokens and the
/// signed-in user id are never written to SharedPreferences, never logged,
/// and are wiped on logout.
class SessionStore {
  SessionStore({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  static const _kUserId = 'co_ride_user_id';
  static const _kSessionToken = 'co_ride_session_token';
  static const _kSessionExpiry = 'co_ride_session_expiry';
  static const _kAccessToken = 'co_ride_api_access_token';
  static const _kRefreshToken = 'co_ride_api_refresh_token';

  final FlutterSecureStorage _storage;

  Future<void> saveSession({
    required String userId,
    required String token,
    Duration validFor = const Duration(days: 7),
  }) async {
    final expiry = DateTime.now().add(validFor).toIso8601String();
    await _storage.write(key: _kUserId, value: userId);
    await _storage.write(key: _kSessionToken, value: token);
    await _storage.write(key: _kSessionExpiry, value: expiry);
  }

  /// Returns the user id only when the session token exists and has not
  /// expired. Expired sessions are cleared and treated as signed out.
  Future<String?> currentUserId() async {
    final expiryRaw = await _storage.read(key: _kSessionExpiry);
    final token = await _storage.read(key: _kSessionToken);
    if (expiryRaw == null || token == null) return null;
    final expiry = DateTime.tryParse(expiryRaw);
    if (expiry == null || expiry.isBefore(DateTime.now())) {
      await clear();
      return null;
    }
    return _storage.read(key: _kUserId);
  }

  /// API JWT tokens (FastAPI backend). Stored in secure storage only,
  /// same as the session token. The access token is short-lived (30 min);
  /// the refresh token (7 days) renews it.
  Future<void> saveApiTokens({
    required String accessToken,
    required String refreshToken,
  }) async {
    await _storage.write(key: _kAccessToken, value: accessToken);
    await _storage.write(key: _kRefreshToken, value: refreshToken);
  }

  Future<String?> readAccessToken() => _storage.read(key: _kAccessToken);

  Future<String?> readRefreshToken() => _storage.read(key: _kRefreshToken);

  Future<void> clear() async {
    await _storage.delete(key: _kUserId);
    await _storage.delete(key: _kSessionToken);
    await _storage.delete(key: _kSessionExpiry);
    await _storage.delete(key: _kAccessToken);
    await _storage.delete(key: _kRefreshToken);
  }
}

/// Demo auth: OTP is simulated. The OTP screen accepts any 6-digit code
/// in the demo build and says so on screen — production uses the FastAPI
/// backend's /auth/request-otp + /auth/verify-otp (see backend/README.md).
/// A fresh profile is created on first sign-in for the verified number.
class DemoAuthRepository implements AuthRepository {
  DemoAuthRepository(this.rides, this.session);

  final DemoRideRepository rides;
  final SessionStore session;

  @override
  Future<void> sendOtp(String phone) async {
    final normalised = normalisePkPhone(phone);
    if (normalised == null) {
      throw StateError('Enter a valid Pakistani mobile number.');
    }
    // Demo only: no SMS is sent. The FastAPI backend sends a real SMS.
  }

  @override
  Future<AppUser> verifyOtp(String phone, String code) async {
    final normalised = normalisePkPhone(phone);
    if (normalised == null) {
      throw StateError('Enter a valid Pakistani mobile number.');
    }
    if (!isValidOtp(code)) {
      throw StateError('Enter the 6-digit code.');
    }
    final existing = rides.users.values.where((u) => u.phone == normalised);
    // OTP success = phone verified. A returning user keeps their
    // profile; a new user starts with the 'Traveller' placeholder name
    // and no photo, so their profile is incomplete until setup.
    final user = existing.isNotEmpty
        ? existing.first.copyWith(isPhoneVerified: true)
        : AppUser(
            id: 'u-$normalised',
            name: 'Traveller',
            phone: normalised,
            isPhoneVerified: true,
            createdAt: DateTime.now(),
          );
    rides.users[user.id] = user;
    final token = 'demo-session-${user.id}-${DateTime.now().millisecondsSinceEpoch}';
    await session.saveSession(userId: user.id, token: token);
    return user;
  }

  @override
  Future<AppUser?> currentUser() async {
    final id = await session.currentUserId();
    if (id == null) return null;
    return rides.users[id];
  }

  @override
  Future<void> signOut() async => session.clear();

  @override
  Future<AppUser> updateProfile(AppUser user) async {
    final err = validateDisplayName(user.name);
    if (err != null) throw StateError(err);
    rides.users[user.id] = user;
    return user;
  }
}
