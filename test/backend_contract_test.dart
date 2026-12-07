import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Backend-contract test: the backend is FastAPI + MySQL, FCM only.
/// This test guards the shipped repo against a Firebase backend creeping
/// back in, and asserts the API surface the app depends on exists in
/// the backend code.
void main() {
  test('no Firestore / Firebase backend files ship in the repo', () {
    expect(File('firestore.rules').existsSync(), isFalse);
    expect(Directory('functions').existsSync(), isFalse);
    expect(File('lib/data/firebase_stub.dart').existsSync(), isFalse);
  });

  test('backend has the FastAPI app and the required routes', () {
    final main = File('backend/app/main.py').readAsStringSync();
    expect(main, contains('FastAPI'));
    final routes = [
      File('backend/app/routers/auth.py').readAsStringSync(),
      File('backend/app/routers/statuses.py').readAsStringSync(),
      File('backend/app/routers/requests.py').readAsStringSync(),
      File('backend/app/routers/chats.py').readAsStringSync(),
      File('backend/app/routers/misc.py').readAsStringSync(),
    ].join('\n');
    for (final path in [
      '/auth/request-otp',
      '/auth/verify-otp',
      '"/refresh"',
      '"/feed"',
      '"/statuses"',
      '"/requests/incoming"',
      '"/requests/sent"',
      '"/requests/{request_id}/accept"',
      '"/chats"',
      '"/reviews"',
      '"/reports"',
      '"/blocks"',
      '"/devices/register-token"',
      '"/jobs/expire-statuses"',
    ]) {
      expect(routes, contains(path), reason: 'missing route $path');
    }
  });

  test('backend enforces the profile gate server-side', () {
    final statuses =
        File('backend/app/routers/statuses.py').readAsStringSync();
    final requests =
        File('backend/app/routers/requests.py').readAsStringSync();
    expect(statuses, contains('require_profile_complete'));
    expect(requests, contains('require_profile_complete'));
  });

  test('FCM is the only Firebase usage, via firebase-admin send only', () {
    final notify = File('backend/app/notify.py').readAsStringSync();
    expect(notify, contains('firebase_admin'));
    expect(notify, contains('messaging'));
    final models = File('backend/app/models.py').readAsStringSync();
    expect(models.toLowerCase(), isNot(contains('firestore')));
  });
}
