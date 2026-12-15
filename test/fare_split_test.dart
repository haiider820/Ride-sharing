import 'package:co_ride/core/fare_split.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('no split: the full fare is suggested', () {
    expect(
      suggestedFareShare(fare: 1000, fareSplit: false, companionsAccepted: 2),
      1000,
    );
  });

  test('split between poster and one companion', () {
    expect(
      suggestedFareShare(fare: 1000, fareSplit: true, companionsAccepted: 1),
      500,
    );
  });

  test('split between poster and three companions', () {
    expect(
      suggestedFareShare(fare: 1000, fareSplit: true, companionsAccepted: 3),
      250,
    );
  });

  test('a zero fare stays zero', () {
    expect(
      suggestedFareShare(fare: 0, fareSplit: true, companionsAccepted: 1),
      0,
    );
  });
}
