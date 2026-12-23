import 'package:co_ride/models/models.dart';
import 'package:co_ride/theme/co_ride_theme.dart';
import 'package:co_ride/widgets/ride_offers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:haider_ui/haider_ui.dart';

final _requester = AppUser(
  id: 'u-rider',
  name: 'Sara Malik',
  phone: '03001234567',
  rating: 4.5,
  ratingCount: 3,
  tripCount: 4,
  isVerified: true,
  createdAt: DateTime(2026),
);

final _offer = RideRequest(
  id: 'req-1',
  rideStatusId: 'ride-1',
  requesterId: 'u-rider',
  message: 'Pickup near the mall?',
  offerFare: 1500,
  requestType: RequestType.companion,
  createdAt: DateTime(2026),
);

final _declined = RideRequest(
  id: 'req-2',
  rideStatusId: 'ride-1',
  requesterId: 'u-me',
  status: RequestState.declined,
  cancelReason: 'Fare too low',
  offerFare: 900,
  createdAt: DateTime(2026),
);

final _ride = RideStatus(
  id: 'ride-1',
  userId: 'u-driver',
  originText: 'Lahore',
  destinationText: 'Multan',
  departureTime: DateTime.now().add(const Duration(hours: 5)),
  companionLimit: 3,
  askedFare: 1200,
  createdAt: DateTime(2026),
);

Widget _app(Future<void> Function(BuildContext) onOpen) {
  return HaiderScope.palette(
    palette: CoRidePalette.palette,
    child: MaterialApp(
      theme: CoRidePalette.theme,
      home: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: ElevatedButton(
              onPressed: () => onOpen(context),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('offer popup shows the bid and returns Accept', (tester) async {
    OfferPromptAction? result;
    await tester.pumpWidget(
      _app((context) async {
        result = await showOfferPrompt(
          context,
          request: _offer,
          status: null,
          requester: _requester,
        );
      }),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('New ride offer'), findsOneWidget);
    expect(find.text('Sara Malik'), findsOneWidget);
    expect(find.textContaining('Offer Rs 1500'), findsOneWidget);
    expect(find.text('"Pickup near the mall?"'), findsOneWidget);

    await tester.tap(find.text('Accept'));
    await tester.pumpAndSettle();

    expect(result, OfferPromptAction.accept);
  });

  testWidgets('offer popup returns Decline and Later', (tester) async {
    OfferPromptAction? result;
    await tester.pumpWidget(
      _app((context) async {
        result = await showOfferPrompt(
          context,
          request: _offer,
          status: null,
          requester: _requester,
        );
      }),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Decline'));
    await tester.pumpAndSettle();
    expect(result, OfferPromptAction.decline);

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Later'));
    await tester.pumpAndSettle();
    expect(result, OfferPromptAction.dismissed);
  });

  testWidgets('booking summary shows the seat breakdown before sending',
      (tester) async {
    bool? confirmed;
    await tester.pumpWidget(
      _app((context) async {
        confirmed = await showBookingSummary(
          context,
          status: _ride,
          seats: 2,
          totalOffer: 600,
          requestType: RequestType.companion,
        );
      }),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('Review your booking'), findsOneWidget);
    expect(find.text('2 seats'), findsOneWidget);
    expect(find.text('Rs 600 total'), findsOneWidget);
    expect(find.text('Rs 300 per seat · 2 seats'), findsOneWidget);

    await tester.tap(find.text('Confirm booking'));
    await tester.pumpAndSettle();
    expect(confirmed, isTrue);
  });

  testWidgets('declined prompt shows the driver fare and resends an edited fare',
      (tester) async {
    OfferResend? result;
    await tester.pumpWidget(
      _app((context) async {
        result = await showDeclinedOfferPrompt(
          context,
          request: _declined,
          status: _ride,
        );
      }),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('Offer declined'), findsOneWidget);
    expect(find.text('Fare too low'), findsOneWidget);
    expect(find.text('Driver fare Rs 1200'), findsOneWidget);
    expect(find.text('Your offer Rs 900'), findsOneWidget);

    // The field is prefilled with the previous offer; the companion edits it.
    final field = find.byType(TextField).last;
    expect(tester.widget<TextField>(field).controller?.text, '900');
    await tester.enterText(field, '1000');
    await tester.tap(find.text('Send request again'));
    await tester.pumpAndSettle();

    expect(result?.fare, 1000);
  });

  testWidgets('declined prompt on a closed ride offers no resend', (tester) async {
    OfferResend? result;
    await tester.pumpWidget(
      _app((context) async {
        result = await showDeclinedOfferPrompt(
          context,
          request: _declined,
          status: null,
        );
      }),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('This ride is no longer open.'), findsOneWidget);
    expect(find.text('Send request again'), findsNothing);

    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(result, isNull);
  });
}
