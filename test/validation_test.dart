import 'package:co_ride/core/validation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('PK phone', () {
    test('accepts 03XX-XXXXXXX and +92 forms', () {
      expect(normalisePkPhone('0301-2345678'), '03012345678');
      expect(normalisePkPhone('+92 301 2345678'), '03012345678');
      expect(normalisePkPhone('03012345678'), '03012345678');
    });

    test('rejects short, landline and foreign numbers', () {
      expect(isValidPkPhone('0301234567'), isFalse);
      expect(isValidPkPhone('021-1234567'), isFalse);
      expect(isValidPkPhone('+1 555 123 4567'), isFalse);
      expect(isValidPkPhone(''), isFalse);
    });
  });

  group('departure', () {
    test('must be in the future and within 30 days', () {
      final now = DateTime(2026, 12, 7, 12);
      expect(validateDeparture(now.subtract(const Duration(hours: 1)), now: now),
          isNotNull);
      expect(validateDeparture(now.add(const Duration(days: 31)), now: now),
          isNotNull);
      expect(validateDeparture(now.add(const Duration(hours: 2)), now: now),
          isNull);
    });
  });

  group('companion limit', () {
    test('1–6 only', () {
      expect(validateCompanionLimit(0), isNotNull);
      expect(validateCompanionLimit(7), isNotNull);
      expect(validateCompanionLimit(1), isNull);
      expect(validateCompanionLimit(6), isNull);
    });
  });

  group('place names', () {
    test('letters only — no digits, URLs or markup', () {
      expect(validatePlaceName('Rawalpindi', 'To'), isNull);
      expect(validatePlaceName('DHA Phase 5', 'From'), isNotNull);
      expect(validatePlaceName('https://evil.example', 'To'), isNotNull);
      expect(validatePlaceName('<script>', 'To'), isNotNull);
    });
  });

  group('free text sanitising', () {
    test('strips tags and control chars, caps length', () {
      expect(sanitiseFreeText('<script>alert(1)</script> hello'),
          'alert(1) hello');
      expect(sanitiseFreeText('a' * 400).length, 300);
      expect(sanitiseFreeText('  hello  '), 'hello');
    });
  });

  group('city', () {
    test('required for a complete profile', () {
      expect(validateCity(''), isNotNull);
      expect(validateCity('Lahore'), isNull);
    });
  });

  group('package', () {
    test('description required, weight 0.1–30 kg', () {
      expect(validatePackageDescription(''), isNotNull);
      expect(validatePackageDescription('Books'), isNull);
      expect(validatePackageWeight(null), isNotNull);
      expect(validatePackageWeight(0), isNotNull);
      expect(validatePackageWeight(31), isNotNull);
      expect(validatePackageWeight(8), isNull);
    });
  });

  group('OTP', () {
    test('exactly 6 digits', () {
      expect(isValidOtp('123456'), isTrue);
      expect(isValidOtp('12345'), isFalse);
      expect(isValidOtp('12345a'), isFalse);
    });
  });
}
