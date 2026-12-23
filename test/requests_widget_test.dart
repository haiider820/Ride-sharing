import 'package:co_ride/data/repositories.dart';
import 'package:co_ride/data/session_store.dart';
import 'package:co_ride/models/models.dart';
import 'package:co_ride/providers.dart';
import 'package:co_ride/screens/status.dart';
import 'package:co_ride/theme/co_ride_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:haider_ui/haider_ui.dart';

AppUser _user(String id, String name) => AppUser(
      id: id,
      name: name,
      phone: '03000000001',
      city: 'Lahore',
      createdAt: DateTime.now(),
    );

RideStatus _status({
  required String id,
  required String userId,
  required String destination,
  RideStatusState state = RideStatusState.active,
  double? askedFare,
}) =>
    RideStatus(
      id: id,
      userId: userId,
      originText: 'Lahore',
      destinationText: destination,
      departureTime: DateTime.now().add(const Duration(days: 1)),
      companionLimit: 2,
      state: state,
      askedFare: askedFare,
      estimatedFare: askedFare == null ? null : askedFare - 100,
      createdAt: DateTime.now(),
    );

RideRequest _request({
  required String id,
  required String statusId,
  required String requesterId,
  RequestState state = RequestState.pending,
  RideStatusState rideState = RideStatusState.active,
  double? offerFare,
}) =>
    RideRequest(
      id: id,
      rideStatusId: statusId,
      requesterId: requesterId,
      status: state,
      rideState: rideState,
      offerFare: offerFare,
      createdAt: DateTime.now(),
    );

/// Stand-in for the real notifier so a widget test can pin the list.
class _IncomingStub extends IncomingRequestsNotifier {
  _IncomingStub(this.items);

  final List<RideRequest> items;

  @override
  Future<List<RideRequest>> build() async => items;
}

class _SentStub extends SentRequestsNotifier {
  _SentStub(this.items);

  final List<RideRequest> items;

  @override
  Future<List<RideRequest>> build() async => items;
}

Widget _app({
  required DemoRideRepository repo,
  required AppUser me,
  required List<RideRequest> incoming,
  required List<RideRequest> sent,
}) {
  return ProviderScope(
    overrides: [
      rideRepoProvider.overrideWithValue(repo),
      authProvider.overrideWith((ref) {
        final notifier = AuthNotifier(DemoAuthRepository(repo, SessionStore()));
        notifier.state = me;
        return notifier;
      }),
      incomingRequestsProvider.overrideWith(() => _IncomingStub(incoming)),
      sentRequestsProvider.overrideWith(() => _SentStub(sent)),
    ],
    child: HaiderScope.palette(
      palette: CoRidePalette.palette,
      child: MaterialApp(
        theme: CoRidePalette.theme,
        home: const RequestsScreen(),
      ),
    ),
  );
}

void main() {
  testWidgets('pending requests and fares stay in Active, old ones in History',
      (tester) async {
    final repo = DemoRideRepository();
    final me = _user('u-me', 'Poster');
    final rider = _user('u-rider', 'Rider');
    repo.users[me.id] = me;
    repo.users[rider.id] = rider;

    // The pending request is on a live ride asking Rs 1500; the rider
    // offered Rs 1300.
    final live = _status(
      id: 's-live',
      userId: me.id,
      destination: 'Islamabad',
      askedFare: 1500,
    );
    repo.statuses[live.id] = live;
    final pending = _request(
      id: 'r-pending',
      statusId: live.id,
      requesterId: rider.id,
      offerFare: 1300,
    );

    // An accepted request whose ride already ended belongs to history.
    final ended = _status(
      id: 's-ended',
      userId: me.id,
      destination: 'Multan',
      state: RideStatusState.completed,
      askedFare: 900,
    );
    repo.statuses[ended.id] = ended;
    final acceptedEnded = _request(
      id: 'r-ended',
      statusId: ended.id,
      requesterId: rider.id,
      state: RequestState.accepted,
      rideState: RideStatusState.completed,
      offerFare: 850,
    );

    // A declined request I sent belongs to history too.
    final declined = _status(
      id: 's-declined',
      userId: rider.id,
      destination: 'Karachi',
      askedFare: 2000,
    );
    repo.statuses[declined.id] = declined;
    final sentDeclined = _request(
      id: 'r-declined',
      statusId: declined.id,
      requesterId: me.id,
      state: RequestState.declined,
      offerFare: 1800,
    );

    await tester.pumpWidget(_app(
      repo: repo,
      me: me,
      incoming: [pending, acceptedEnded],
      sent: [sentDeclined],
    ));
    await tester.pumpAndSettle();

    // Active tab: the poster sees both the asking fare and the offer.
    expect(find.text('Fare Rs 1500'), findsOneWidget);
    expect(find.text('Offer Rs 1300'), findsOneWidget);
    // The ended ride's history is not mixed into Active.
    expect(find.textContaining('Multan'), findsNothing);
    expect(find.textContaining('Karachi'), findsNothing);

    // History tab: the ended accepted request and my declined request,
    // each still showing fare and offer.
    await tester.tap(find.text('History'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Multan'), findsOneWidget);
    expect(find.text('Fare: Rs 900'), findsOneWidget);
    expect(find.text('Offer: Rs 850'), findsOneWidget);
    expect(find.textContaining('Karachi'), findsOneWidget);
    expect(find.text('Offer: Rs 1800'), findsOneWidget);
    // The live request stays out of history.
    expect(find.textContaining('Islamabad'), findsNothing);
  });
}
