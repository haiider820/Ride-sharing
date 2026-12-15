import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Backend-contract test: the backend is plain PHP + MySQL (no framework,
/// no Composer). Guards the shipped repo against the removed Python
/// backend creeping back in and asserts the shared pieces the API builds
/// on exist.
void main() {
  test('the Python backend is gone', () {
    expect(Directory('backend').existsSync(), isFalse);
    expect(File('backend/requirements.txt').existsSync(), isFalse);
    expect(File('backend/app/main.py').existsSync(), isFalse);
  });

  test('PHP backend layout is present', () {
    for (final path in [
      'php/schema.sql',
      'php/config.example.php',
      'php/api/db.php',
      'php/api/lib/jwt.php',
      'php/api/lib/auth.php',
      'php/api/lib/response.php',
      'php/api/lib/validate.php',
      'php/api/lib/geo.php',
      'php/api/lib/pricing.php',
    ]) {
      expect(File(path).existsSync(), isTrue, reason: 'missing $path');
    }
  });

  test('schema is MySQL only (no SQLite fallback)', () {
    final schema = File('php/schema.sql').readAsStringSync().toLowerCase();
    expect(schema, contains('engine=innodb'));
    expect(schema, isNot(contains('sqlite')));
  });

  test('the API layer uses PDO prepared statements', () {
    final db = File('php/api/db.php').readAsStringSync();
    expect(db, contains('PDO'));
    expect(db, contains('prepare('));
    expect(db, contains('ATTR_EMULATE_PREPARES'));
  });

  test('secrets stay out of the repo', () {
    expect(File('php/config.php').existsSync(), isFalse);
  });
}
