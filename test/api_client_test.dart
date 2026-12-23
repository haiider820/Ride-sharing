import 'dart:convert';
import 'dart:io';

import 'package:co_ride/data/api_client.dart';
import 'package:co_ride/data/api_mappers.dart';
import 'package:co_ride/data/api_repository.dart';
import 'package:co_ride/data/extras_repository.dart';
import 'package:co_ride/data/session_store.dart';
import 'package:co_ride/models/models.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// Mock secure storage: the real flutter_secure_storage talks to a
/// platform method channel, which does not exist in tests.
void _mockSecureStorage(Map<String, String> store) {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
    const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
    (MethodCall call) async {
      final args = (call.arguments as Map?)?.cast<String, dynamic>() ?? {};
      switch (call.method) {
        case 'read':
          return store[args['key'] as String];
        case 'write':
          store[args['key'] as String] = args['value'] as String;
          return null;
        case 'delete':
          store.remove(args['key'] as String);
          return null;
        case 'deleteAll':
          store.clear();
          return null;
        default:
          return null;
      }
    },
  );
}

const _userJson = {
  'id': 'u-1',
  'name': 'Ayesha Khan',
  'phone': '03011234567',
  'photo_url': 'https://example.com/a.jpg',
  'city': 'Lahore',
  'bio': null,
  'gender': 'female',
  'is_verified': true,
  'is_phone_verified': true,
  'is_profile_complete': true,
  'rating': 4.8,
  'rating_count': 12,
  'trip_count': 14,
  'created_at': '2026-12-01T10:00:00',
};

Map<String, dynamic> _statusJson({String id = 's-1'}) => {
      'id': id,
      'user_id': 'u-1',
      'origin_text': 'DHA Lahore',
      'destination_text': 'Rawalpindi',
      'departure_time': '2030-01-01T15:00:00',
      'return_time': '2030-01-01T21:30:00',
      'trip_type': 'two_way',
      'notes': '',
      'companion_limit': 2,
      'companions_accepted': 0,
      'gender_preference': 'any',
      'has_vehicle': true,
      'vehicle_details': 'Honda City',
      'fare_split': true,
      'accepts_package': true,
      'package_terms': 'One parcel up to 15 kg.',
      'post_type': 'rideShare',
      'tags': [],
      'status': 'active',
      'created_at': '2026-12-07T10:00:00',
      'poster': _userJson,
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ApiClient', () {
    test('GET sends the Bearer token and parses the feed', () async {
      final store = <String, String>{};
      _mockSecureStorage(store);
      final session = SessionStore();
      await session.saveApiTokens(
        accessToken: 'access-1',
        refreshToken: 'refresh-1',
      );
      String? seenAuth;
      final mock = MockClient((request) async {
        seenAuth = request.headers['Authorization'];
        if (request.url.path.endsWith('/statuses/list.php')) {
          return http.Response(
            jsonEncode({'ok': true, 'data': [_statusJson()]}),
            200,
          );
        }
        return http.Response('not found', 404);
      });
      final client = ApiClient(
        baseUrl: 'https://api.co-ride.test/api',
        session: session,
        httpClient: mock,
      );
      final repo = ApiRideRepository(client);
      final feed = await repo.feed();
      expect(seenAuth, 'Bearer access-1');
      expect(feed.length, 1);
      expect(feed.first.destinationText, 'Rawalpindi');
      expect(feed.first.acceptsPackage, isTrue);
    });

    test('403 maps to a profile-gate ApiException', () async {
      final store = <String, String>{};
      _mockSecureStorage(store);
      final session = SessionStore();
      await session.saveApiTokens(
        accessToken: 'access-1',
        refreshToken: 'refresh-1',
      );
      final mock = MockClient((request) async {
        return http.Response(
          jsonEncode({
            'ok': false,
            'error': 'require_profile_complete',
            'message': 'Complete your profile first.',
          }),
          403,
        );
      });
      final client = ApiClient(
        baseUrl: 'https://api.co-ride.test/api',
        session: session,
        httpClient: mock,
      );
      final repo = ApiRideRepository(client);
      try {
        await repo.feed();
        fail('expected ApiException');
      } on ApiException catch (e) {
        expect(e.isProfileGate, isTrue);
        expect(e.message, contains('Complete your profile'));
      }
    });

    test('401 refreshes the token once and retries', () async {
      final store = <String, String>{};
      _mockSecureStorage(store);
      final session = SessionStore();
      await session.saveApiTokens(
        accessToken: 'stale-access',
        refreshToken: 'refresh-1',
      );
      var feedCalls = 0;
      final mock = MockClient((request) async {
        if (request.url.path.endsWith('/auth/refresh.php')) {
          return http.Response(
            jsonEncode({
              'ok': true,
              'data': {
                'access_token': 'fresh-access',
                'refresh_token': 'refresh-2',
              },
            }),
            200,
          );
        }
        if (request.url.path.endsWith('/statuses/list.php')) {
          feedCalls++;
          if (feedCalls == 1) return http.Response('unauthorized', 401);
          return http.Response(
            jsonEncode({'ok': true, 'data': [_statusJson()]}),
            200,
          );
        }
        return http.Response('not found', 404);
      });
      final client = ApiClient(
        baseUrl: 'https://api.co-ride.test/api',
        session: session,
        httpClient: mock,
      );
      final feed = await ApiRideRepository(client).feed();
      expect(feedCalls, 2);
      expect(await session.readAccessToken(), 'fresh-access');
      expect(feed.length, 1);
    });

    test('upload reports byte progress and retries once on 401', () async {
      final store = <String, String>{};
      _mockSecureStorage(store);
      final session = SessionStore();
      await session.saveApiTokens(
        accessToken: 'stale-access',
        refreshToken: 'refresh-1',
      );
      final dir = Directory.systemTemp.createTempSync('co_ride_upload');
      final file = File('${dir.path}${Platform.pathSeparator}doc.png')
        ..writeAsBytesSync(List<int>.filled(4096, 7));
      var uploads = 0;
      final mock = MockClient((request) async {
        if (request.url.path.endsWith('/auth/refresh.php')) {
          return http.Response(
            jsonEncode({
              'ok': true,
              'data': {
                'access_token': 'fresh-access',
                'refresh_token': 'refresh-2',
              },
            }),
            200,
          );
        }
        if (request.url.path.endsWith('/photos/upload.php')) {
          uploads++;
          if (uploads == 1) return http.Response('unauthorized', 401);
          return http.Response(
            jsonEncode({
              'ok': true,
              'data': {'id': '9', 'url': '/photos/get.php?id=9'},
            }),
            201,
          );
        }
        return http.Response('not found', 404);
      });
      final client = ApiClient(
        baseUrl: 'https://api.co-ride.test/api',
        session: session,
        httpClient: mock,
      );
      final progress = <double>[];
      final data = await client.uploadFile(
        '/photos/upload.php',
        filePath: file.path,
        field: 'file',
        fields: {'kind': 'driver_id'},
        onProgress: progress.add,
      ) as Map<String, dynamic>;

      expect(uploads, 2);
      expect(progress, isNotEmpty);
      expect(progress.last, closeTo(1, 0.0001));
      expect(data['url'], '/photos/get.php?id=9');
      expect(await session.readAccessToken(), 'fresh-access');
      dir.deleteSync(recursive: true);
    });
  });

  group('mappers', () {
    test('statusFromJson reads the poster and flags', () {
      final (status: status, poster: poster) = statusFromJson(_statusJson());
      expect(status.postType.name, 'rideShare');
      expect(status.acceptsPackage, isTrue);
      expect(status.tripType, TripType.twoWay);
      expect(status.isRoundTrip, isTrue);
      expect(status.returnTime, DateTime.parse('2030-01-01T21:30:00'));
      expect(poster!.name, 'Ayesha Khan');
      expect(poster.phone, '03011234567');
      expect(poster.gender, 'female');
    });

    test('a status without trip fields is one-way', () {
      final json = _statusJson()..remove('trip_type')..remove('return_time');
      final (status: status, poster: _) = statusFromJson(json);
      expect(status.tripType, TripType.oneWay);
      expect(status.isRoundTrip, isFalse);
      expect(status.returnTime, isNull);
    });

    test('tracking JSON includes the live trail points', () async {
      final store = <String, String>{};
      _mockSecureStorage(store);
      final session = SessionStore();
      await session.saveApiTokens(
        accessToken: 'access-1',
        refreshToken: 'refresh-1',
      );
      final mock = MockClient((request) async {
        return http.Response(
          jsonEncode({
            'ok': true,
            'data': [
              {
                'user_id': 'u-2',
                'name': 'Bilal',
                'lat': 31.52,
                'lng': 74.35,
                'updated_at': '2026-12-14 10:00:10',
                'trail': [
                  {'lat': 31.51, 'lng': 74.34, 'at': '2026-12-14 10:00:00'},
                  {'lat': 31.52, 'lng': 74.35, 'at': '2026-12-14 10:00:10'},
                ],
              },
            ],
          }),
          200,
        );
      });
      final client = ApiClient(
        baseUrl: 'https://api.co-ride.test/api',
        session: session,
        httpClient: mock,
      );
      final positions = await ApiExtrasRepository(client).getTracking('s-1');
      expect(positions, hasLength(1));
      expect(positions.first.name, 'Bilal');
      expect(positions.first.trail, hasLength(2));
      expect(positions.first.trail.last.lat, 31.52);
      expect(positions.first.trail.last.lng, 74.35);
    });

    test('requestFromJson reads package fields', () {
      final (request: req, requester: _) = requestFromJson({
        'id': 'r-1',
        'ride_status_id': 's-1',
        'requester_id': 'u-2',
        'message': 'Hi',
        'status': 'pending',
        'request_type': 'package',
        'package_description': 'Books',
        'package_size': 'm',
        'package_weight': 8,
        'dropoff_contact': 'Hina, 03005551234',
        'created_at': '2026-12-07T10:00:00',
      });
      expect(req.requestType.name, 'package');
      expect(req.packageDescription, 'Books');
      expect(req.packageWeightKg, 8);
      expect(req.dropOffContact, 'Hina, 03005551234');
    });
  });
}
