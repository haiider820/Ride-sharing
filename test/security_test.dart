import 'package:co_ride/core/security.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('phone masking', () {
    test('masks all but the last 3 digits', () {
      expect(maskPhone('03012345678'), '03xx-xxxx678');
      expect(maskPhone('+92 301 2345678'), '03xx-xxxx678');
      expect(maskPhone('not-a-number'), '03xx-xxxxxxx');
    });
  });

  group('OTP cooldown', () {
    test('blocks resend for 60 s, then allows it', () {
      final cooldown = OtpCooldown();
      expect(cooldown.canResend, isTrue);
      cooldown.markSent();
      expect(cooldown.canResend, isFalse);
      expect(cooldown.remaining.inSeconds, greaterThan(0));
      cooldown.markSentAt(
        DateTime.now().subtract(const Duration(seconds: 61)),
      );
      expect(cooldown.canResend, isTrue);
    });
  });

  group('rate limiter', () {
    test('allows N actions per window, then blocks', () {
      final limiter = RateLimiter(
        maxActions: 3,
        window: const Duration(days: 1),
      );
      expect(limiter.tryTake(), isTrue);
      expect(limiter.tryTake(), isTrue);
      expect(limiter.tryTake(), isTrue);
      expect(limiter.tryTake(), isFalse);
      expect(limiter.remainingInWindow, 0);
    });

    test('old actions fall out of the window', () {
      final limiter = RateLimiter(
        maxActions: 1,
        window: const Duration(hours: 1),
      );
      final now = DateTime.now();
      expect(limiter.tryTake(now.subtract(const Duration(hours: 2))),
          isTrue);
      expect(limiter.tryTake(now), isTrue);
    });
  });

  group('coarse geo', () {
    test('rounds to ~1 km', () {
      final c = coarseGeo(31.52045, 74.35871);
      expect(c.lat, 31.52);
      expect(c.lng, 74.359);
    });
  });
}
