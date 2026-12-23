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
  static const _kLightTheme = 'co_ride_light_theme';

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

  /// API JWT tokens (CO-Ride API). Stored in secure storage only,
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

  /// Theme choice is a preference, not a session: it survives logout.
  /// Light is the default (Apple-style); the Settings switch persists
  /// either choice.
  Future<bool> readLightTheme() async {
    final raw = await _storage.read(key: _kLightTheme);
    return raw == null ? true : raw == 'true';
  }

  Future<void> saveLightTheme(bool light) =>
      _storage.write(key: _kLightTheme, value: light ? 'true' : 'false');

  Future<void> clear() async {
    await _storage.delete(key: _kUserId);
    await _storage.delete(key: _kSessionToken);
    await _storage.delete(key: _kSessionExpiry);
    await _storage.delete(key: _kAccessToken);
    await _storage.delete(key: _kRefreshToken);
  }
}

/// Demo admin credentials (demo build only — the real admin account is
/// created from ADMIN_EMAIL/ADMIN_PASSWORD on the backend).
const demoAdminEmail = 'admin@co-ride.demo';
const demoAdminPassword = 'Admin123!';

/// Demo auth: email + password, held in memory for the demo build.
/// Production uses the CO-Ride API's /auth/signup and /auth/login.
/// A fresh profile is created on first sign-up; completing name + city
/// unlocks posting and requesting.
class DemoAuthRepository implements AuthRepository {
  DemoAuthRepository(this.rides, this.session);

  final DemoRideRepository rides;
  final SessionStore session;

  /// email -> password, demo only (never persisted).
  final Map<String, String> _passwords = {};

  @override
  Future<AppUser> signUp({
    required String name,
    required String email,
    required String password,
    String? gender,
  }) async {
    final nameErr = validateDisplayName(name);
    if (nameErr != null) throw StateError(nameErr);
    final emailErr = validateEmail(email);
    if (emailErr != null) throw StateError(emailErr);
    final passwordErr = validatePassword(password);
    if (passwordErr != null) throw StateError(passwordErr);

    final normalised = normaliseEmail(email);
    if (_passwords.containsKey(normalised) ||
        rides.users.values.any((u) => u.email == normalised)) {
      throw StateError('An account with this email already exists.');
    }
    final user = AppUser(
      id: 'u-$normalised',
      name: name.trim(),
      phone: '',
      email: normalised,
      gender: gender,
      createdAt: DateTime.now(),
    );
    rides.users[user.id] = user;
    _passwords[normalised] = password;
    await _save(user);
    return user;
  }

  @override
  Future<AppUser> signIn({
    required String email,
    required String password,
  }) async {
    final normalised = normaliseEmail(email);
    // The demo admin signs in with a fixed demo-only password so the
    // in-app admin dashboard can be demonstrated without a server.
    if (normalised == demoAdminEmail && password == demoAdminPassword) {
      final admin = rides.users['u-admin'];
      if (admin != null) {
        await _save(admin);
        return admin;
      }
    }
    final stored = _passwords[normalised];
    if (stored == null || stored != password) {
      throw StateError('Incorrect email or password.');
    }
    AppUser? user;
    for (final u in rides.users.values) {
      if (u.email == normalised) {
        user = u;
        break;
      }
    }
    if (user == null) throw StateError('Incorrect email or password.');
    await _save(user);
    return user;
  }

  Future<void> _save(AppUser user) async {
    final token =
        'demo-session-${user.id}-${DateTime.now().millisecondsSinceEpoch}';
    await session.saveSession(userId: user.id, token: token);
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
