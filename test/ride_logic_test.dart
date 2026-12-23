import 'package:co_ride/data/api_mappers.dart';
import 'package:co_ride/data/demo_seed.dart';
import 'package:co_ride/data/repositories.dart';
import 'package:co_ride/models/models.dart';
import 'package:co_ride/widgets/driver_gate.dart';
import 'package:flutter_test/flutter_test.dart';

AppUser testUser(String id, String name, {String? city}) => AppUser(
      id: id,
      name: name,
      phone: '0300000000${id.substring(id.length - 1)}',
      photoUrl: 'https://example.com/photos/$id.jpg',
      city: city ?? 'Lahore',
      createdAt: DateTime.now(),
    );

RideStatus draft({
  required String userId,
  int limit = 2,
  bool acceptsPackage = false,
  String packageTerms = '',
  DateTime? departure,
}) =>
    RideStatus(
      id: '',
      userId: userId,
      originText: 'DHA Lahore',
      destinationText: 'Rawalpindi',
      departureTime: departure ?? DateTime.now().add(const Duration(days: 1)),
      companionLimit: limit,
      acceptsPackage: acceptsPackage,
      packageTerms: packageTerms,
      createdAt: DateTime.now(),
    );

void main() {
  group('status expiry', () {
    test('a past departure reads as expired and leaves the feed', () async {
      final repo = DemoRideRepository();
      final user = testUser('u-a', 'Ayesha');
      repo.users[user.id] = user;
      final live = await repo.postStatus(draft(userId: user.id));
      expect(live.isLive, isTrue);
      // Simulate the clock passing the departure.
      final stale = live.copyWith(
        departureTime: DateTime.now().subtract(const Duration(hours: 1)),
      );
      repo.statuses[live.id] = stale;
      expect(stale.effectiveStateAt(DateTime.now()),
          RideStatusState.expired);
      expect(stale.isLive, isFalse);
      expect(await repo.feed(), isEmpty);
    });
  });

  group('spots left / matched', () {
    test('accepting fills the last spot and marks the status full', () async {
      final repo = DemoRideRepository();
      final poster = testUser('u-a', 'Ayesha');
      final rider = testUser('u-b', 'Bilal');
      repo.users[poster.id] = poster;
      repo.users[rider.id] = rider;
      final status = await repo.postStatus(draft(userId: poster.id, limit: 1));
      expect(status.spotsLeft, 1);
      final req = await repo.requestToJoin(
        rideStatusId: status.id,
        requesterId: rider.id,
      );
      final answered = await repo.respondToRequest(
        requestId: req.id,
        posterId: poster.id,
        accept: true,
      );
      expect(answered.status, RequestState.accepted);
      final after = await repo.getStatus(status.id);
      expect(after!.companionsAccepted, 1);
      expect(after.spotsLeft, 0);
      expect(after.effectiveStateAt(DateTime.now()), RideStatusState.full);
      // A second request is refused: no spots left.
      final rider2 = testUser('u-c', 'Sara');
      repo.users[rider2.id] = rider2;
      expect(
        () => repo.requestToJoin(
          rideStatusId: status.id,
          requesterId: rider2.id,
        ),
        throwsStateError,
      );
    });

    test('declining leaves spots open', () async {
      final repo = DemoRideRepository();
      final poster = testUser('u-a', 'Ayesha');
      final rider = testUser('u-b', 'Bilal');
      repo.users[poster.id] = poster;
      repo.users[rider.id] = rider;
      final status = await repo.postStatus(draft(userId: poster.id, limit: 1));
      final req = await repo.requestToJoin(
        rideStatusId: status.id,
        requesterId: rider.id,
      );
      await repo.respondToRequest(
        requestId: req.id,
        posterId: poster.id,
        accept: false,
      );
      final after = await repo.getStatus(status.id);
      expect(after!.spotsLeft, 1);
      expect(after.effectiveStateAt(DateTime.now()), RideStatusState.active);
    });

    test('a booking of several seats takes and frees all of them', () async {
      final repo = DemoRideRepository();
      final poster = testUser('u-a', 'Ayesha');
      final rider = testUser('u-b', 'Bilal');
      repo.users[poster.id] = poster;
      repo.users[rider.id] = rider;
      final status = await repo.postStatus(draft(userId: poster.id, limit: 3));

      final req = await repo.requestToJoin(
        rideStatusId: status.id,
        requesterId: rider.id,
        seats: 2,
      );
      expect(req.seats, 2);

      await repo.respondToRequest(
        requestId: req.id,
        posterId: poster.id,
        accept: true,
      );
      final after = await repo.getStatus(status.id);
      expect(after!.companionsAccepted, 2);
      expect(after.spotsLeft, 1);

      await repo.cancelRequest(requestId: req.id, reason: 'done');
      final freed = await repo.getStatus(status.id);
      expect(freed!.companionsAccepted, 0);
      expect(freed.spotsLeft, 3);
      expect(freed.effectiveStateAt(DateTime.now()), RideStatusState.active);
    });

    test('a booking cannot take more seats than are left', () async {
      final repo = DemoRideRepository();
      final poster = testUser('u-a', 'Ayesha');
      final rider = testUser('u-b', 'Bilal');
      repo.users[poster.id] = poster;
      repo.users[rider.id] = rider;
      final status = await repo.postStatus(draft(userId: poster.id, limit: 2));
      expect(
        () => repo.requestToJoin(
          rideStatusId: status.id,
          requesterId: rider.id,
          seats: 3,
        ),
        throwsStateError,
      );
    });
  });

  group('chat unlock gating', () {
    test('no chat before acceptance, chat after', () async {
      final repo = DemoRideRepository();
      final chats = DemoChatRepository(repo);
      final poster = testUser('u-a', 'Ayesha');
      final rider = testUser('u-b', 'Bilal');
      repo.users[poster.id] = poster;
      repo.users[rider.id] = rider;
      final status = await repo.postStatus(draft(userId: poster.id));
      expect(await chats.threadForRide(status.id, rider.id), isNull);
      final req = await repo.requestToJoin(
        rideStatusId: status.id,
        requesterId: rider.id,
      );
      expect(await chats.threadForRide(status.id, rider.id), isNull);
      await repo.respondToRequest(
        requestId: req.id,
        posterId: poster.id,
        accept: true,
      );
      final thread = await chats.threadForRide(status.id, rider.id);
      expect(thread, isNotNull);
      expect(thread!.participantIds, containsAll([poster.id, rider.id]));
      final withMessage = await chats.sendMessage(
        threadId: thread.id,
        senderId: rider.id,
        text: 'Hi, where is the pickup?',
      );
      expect(withMessage.messages.length, 1);
      expect(withMessage.messages.first.text, 'Hi, where is the pickup?');
    });

    test('a non-participant cannot send to a chat', () async {
      final repo = DemoRideRepository();
      final chats = DemoChatRepository(repo);
      final poster = testUser('u-a', 'Ayesha');
      final rider = testUser('u-b', 'Bilal');
      final stranger = testUser('u-c', 'Sara');
      repo.users[poster.id] = poster;
      repo.users[rider.id] = rider;
      repo.users[stranger.id] = stranger;
      final status = await repo.postStatus(draft(userId: poster.id));
      final req = await repo.requestToJoin(
        rideStatusId: status.id,
        requesterId: rider.id,
      );
      await repo.respondToRequest(
        requestId: req.id,
        posterId: poster.id,
        accept: true,
      );
      final thread = (await chats.threadForRide(status.id, rider.id))!;
      expect(
        () => chats.sendMessage(
          threadId: thread.id,
          senderId: stranger.id,
          text: 'hello',
        ),
        throwsStateError,
      );
    });
  });

  group('blocked-user filtering', () {
    test('blocked users never see each other in the feed', () async {
      final repo = seededDemoRepo();
      final me = testUser('u-me', 'Me');
      repo.users[me.id] = me;
      final before = await repo.feed(viewerId: me.id);
      expect(before, isNotEmpty);
      await repo.blockUser(me.id, 'u-ayesha');
      final after = await repo.feed(viewerId: me.id);
      expect(after.any((s) => s.userId == 'u-ayesha'), isFalse);
      // And the blocked user cannot request my status.
      final mine = await repo.postStatus(draft(userId: me.id));
      final ayesha = repo.users['u-ayesha']!;
      expect(
        () => repo.requestToJoin(
          rideStatusId: mine.id,
          requesterId: ayesha.id,
        ),
        throwsStateError,
      );
    });
  });

  group('profile gating', () {
    test('incomplete profile cannot post or request', () async {
      final repo = DemoRideRepository();
      final incomplete = AppUser(
        id: 'u-new',
        name: 'Traveller',
        phone: '03011111111',
        createdAt: DateTime.now(),
      );
      repo.users[incomplete.id] = incomplete;
      expect(
        () => repo.postStatus(draft(userId: incomplete.id)),
        throwsStateError,
      );
      final poster = testUser('u-a', 'Ayesha');
      repo.users[poster.id] = poster;
      final status = await repo.postStatus(draft(userId: poster.id));
      expect(
        () => repo.requestToJoin(
          rideStatusId: status.id,
          requesterId: incomplete.id,
        ),
        throwsStateError,
      );
    });

    test('complete profile can post and request', () async {
      final repo = DemoRideRepository();
      final user = testUser('u-new', 'Ali Raza', city: 'Multan');
      repo.users[user.id] = user;
      final status = await repo.postStatus(draft(userId: user.id));
      expect(status.state, RideStatusState.active);
      final poster = testUser('u-a', 'Ayesha');
      repo.users[poster.id] = poster;
      final other = await repo.postStatus(draft(userId: poster.id));
      final req = await repo.requestToJoin(
        rideStatusId: other.id,
        requesterId: user.id,
      );
      expect(req.status, RequestState.pending);
    });

    test('feed is readable without a profile (preview)', () async {
      final repo = seededDemoRepo();
      final feed = await repo.feed();
      expect(feed, isNotEmpty);
      // Even a user with no profile at all can read it.
      expect(await repo.feed(viewerId: 'u-nobody'), isNotEmpty);
    });

    test('isProfileComplete needs a real name and a city', () {
      // Placeholder name.
      expect(testUser('u-1', 'Traveller').isProfileComplete, isFalse);
      // Missing city.
      expect(
        AppUser(
          id: 'u-2',
          name: 'Ali',
          phone: '03011111111',
          createdAt: DateTime.now(),
        ).isProfileComplete,
        isFalse,
      );
      // Blank city.
      expect(
        AppUser(
          id: 'u-3',
          name: 'Ali',
          phone: '03011111111',
          city: '   ',
          createdAt: DateTime.now(),
        ).isProfileComplete,
        isFalse,
      );
      // All three present — city is optional, not a gating field.
      expect(testUser('u-4', 'Ali Raza').isProfileComplete, isTrue);
      expect(
        AppUser(
          id: 'u-5',
          name: 'Ali Raza',
          phone: '03011111111',
          city: 'Lahore',
          createdAt: DateTime.now(),
        ).isProfileComplete,
        isTrue,
      );
    });
  });

  group('package flow', () {
    test('acceptsPackage flag is stored and visible in the feed', () async {
      final repo = DemoRideRepository();
      final poster = testUser('u-a', 'Ayesha');
      repo.users[poster.id] = poster;
      final status = await repo.postStatus(
        draft(
          userId: poster.id,
          acceptsPackage: true,
          packageTerms: 'Boot space for one parcel up to 15 kg.',
        ),
      );
      expect(status.acceptsPackage, isTrue);
      expect(status.packageTerms, contains('15 kg'));
      expect(status.postType, PostType.rideShare);
      final pkgOnly = await repo.feed(packageOkOnly: true);
      expect(pkgOnly.map((s) => s.id), contains(status.id));
      final plain = await repo.postStatus(draft(userId: poster.id));
      final pkgOnly2 = await repo.feed(packageOkOnly: true);
      expect(pkgOnly2.map((s) => s.id), isNot(contains(plain.id)));
    });

    test('package request needs description + size + weight <= 30 kg', () async {
      final repo = DemoRideRepository();
      final poster = testUser('u-a', 'Ayesha');
      final sender = testUser('u-b', 'Bilal');
      repo.users[poster.id] = poster;
      repo.users[sender.id] = sender;
      final status = await repo.postStatus(
        draft(userId: poster.id, acceptsPackage: true),
      );
      // No description.
      expect(
        () => repo.requestToJoin(
          rideStatusId: status.id,
          requesterId: sender.id,
          requestType: RequestType.package,
          packageSize: PackageSize.m,
          packageWeightKg: 8,
        ),
        throwsStateError,
      );
      // Over the 30 kg limit.
      expect(
        () => repo.requestToJoin(
          rideStatusId: status.id,
          requesterId: sender.id,
          requestType: RequestType.package,
          packageDescription: 'Books',
          packageSize: PackageSize.l,
          packageWeightKg: 45,
        ),
        throwsStateError,
      );
      // Valid package request, with a drop-off contact.
      final req = await repo.requestToJoin(
        rideStatusId: status.id,
        requesterId: sender.id,
        requestType: RequestType.package,
        packageDescription: 'Books and clothes',
        packageSize: PackageSize.m,
        packageWeightKg: 8,
        dropOffContact: 'Hina, 03005551234',
      );
      expect(req.requestType, RequestType.package);
      expect(req.packageDescription, 'Books and clothes');
      expect(req.packageWeightKg, 8);
      expect(req.dropOffContact, 'Hina, 03005551234');
    });

    test('package request refused when the poster does not carry packages', () async {
      final repo = DemoRideRepository();
      final poster = testUser('u-a', 'Ayesha');
      final sender = testUser('u-b', 'Bilal');
      repo.users[poster.id] = poster;
      repo.users[sender.id] = sender;
      final status = await repo.postStatus(draft(userId: poster.id));
      expect(status.acceptsPackage, isFalse);
      expect(
        () => repo.requestToJoin(
          rideStatusId: status.id,
          requesterId: sender.id,
          requestType: RequestType.package,
          packageDescription: 'Books',
          packageSize: PackageSize.m,
          packageWeightKg: 8,
        ),
        throwsStateError,
      );
      // Companion requests still work on the same status.
      final req = await repo.requestToJoin(
        rideStatusId: status.id,
        requesterId: sender.id,
      );
      expect(req.requestType, RequestType.companion);
    });

    test('accepting a package request unlocks chat like a companion request', () async {
      final repo = DemoRideRepository();
      final chats = DemoChatRepository(repo);
      final poster = testUser('u-a', 'Ayesha');
      final sender = testUser('u-b', 'Bilal');
      repo.users[poster.id] = poster;
      repo.users[sender.id] = sender;
      final status = await repo.postStatus(
        draft(userId: poster.id, acceptsPackage: true),
      );
      final req = await repo.requestToJoin(
        rideStatusId: status.id,
        requesterId: sender.id,
        requestType: RequestType.package,
        packageDescription: 'Books',
        packageSize: PackageSize.m,
        packageWeightKg: 8,
      );
      expect(await chats.threadForRide(status.id, sender.id), isNull);
      await repo.respondToRequest(
        requestId: req.id,
        posterId: poster.id,
        accept: true,
      );
      final thread = await chats.threadForRide(status.id, sender.id);
      expect(thread, isNotNull);
      await chats.sendMessage(
        threadId: thread!.id,
        senderId: sender.id,
        text: 'Where should I drop the parcel?',
      );
      expect(thread.messages, isEmpty); // local copy is stale by design
      final refreshed = await chats.threadForRide(status.id, sender.id);
      expect(refreshed!.messages.length, 1);
    });
  });

  group('rate limits in the repository', () {
    test('max 3 statuses a day per user', () async {
      final repo = DemoRideRepository();
      final user = testUser('u-a', 'Ayesha');
      repo.users[user.id] = user;
      for (var i = 0; i < 3; i++) {
        await repo.postStatus(draft(userId: user.id));
      }
      expect(() => repo.postStatus(draft(userId: user.id)),
          throwsStateError);
    });

    test('max 5 requests an hour per user', () async {
      final repo = DemoRideRepository();
      final requester = testUser('u-b', 'Bilal');
      repo.users[requester.id] = requester;
      final ids = <String>[];
      for (var i = 0; i < 6; i++) {
        final poster = testUser('u-p$i', 'Poster $i');
        repo.users[poster.id] = poster;
        final s = await repo.postStatus(draft(userId: poster.id));
        ids.add(s.id);
      }
      for (var i = 0; i < 5; i++) {
        await repo.requestToJoin(
          rideStatusId: ids[i],
          requesterId: requester.id,
        );
      }
      expect(
        () => repo.requestToJoin(
          rideStatusId: ids[5],
          requesterId: requester.id,
        ),
        throwsStateError,
      );
    });
  });

  group('request history', () {
    RideRequest request({
      RequestState status = RequestState.pending,
      RideStatusState rideState = RideStatusState.active,
    }) =>
        RideRequest(
          id: 'r-1',
          rideStatusId: 's-1',
          requesterId: 'u-b',
          status: status,
          rideState: rideState,
          createdAt: DateTime.now(),
        );

    test('open requests stay in the active tab', () {
      expect(request().isHistory, isFalse);
      expect(request(status: RequestState.accepted).isHistory, isFalse);
    });

    test('declined, cancelled and expired requests move to history', () {
      for (final status in [
        RequestState.declined,
        RequestState.cancelled,
        RequestState.expired,
      ]) {
        expect(request(status: status).isHistory, isTrue, reason: '$status');
      }
    });

    test('accepted requests move to history when the ride ended', () {
      for (final state in [
        RideStatusState.completed,
        RideStatusState.cancelled,
        RideStatusState.expired,
      ]) {
        expect(
          request(status: RequestState.accepted, rideState: state).isHistory,
          isTrue,
          reason: '$state',
        );
      }
    });

    test('the API ride state drives history', () {
      final parsed = requestFromJson({
        'id': 'r-1',
        'ride_status_id': 's-1',
        'requester_id': 'u-b',
        'status': 'accepted',
        'offer_fare': 900,
        'seats': 2,
        'created_at': '2026-01-01T10:00:00',
        'ride_status': {'id': 's-1', 'status': 'completed'},
      }).request;
      expect(parsed.rideState, RideStatusState.completed);
      expect(parsed.isHistory, isTrue);
      expect(parsed.offerFare, 900);
      expect(parsed.seats, 2);
    });
  });

  group('driver gate', () {
    test('only approved driver accounts can post rides', () {
      final user = testUser('u-1', 'Ayesha');
      expect(driverCanPost(user), isFalse);
      expect(driverCanPost(user.copyWith(isDriverVerified: true)), isTrue);
      expect(
        driverCanPost(user.copyWith(driverStatus: DriverStatus.approved)),
        isTrue,
      );
      expect(
        driverCanPost(user.copyWith(driverStatus: DriverStatus.pending)),
        isFalse,
      );
      expect(driverCanPost(null), isFalse);
    });
  });

  group('favourites', () {    test('toggle adds then removes a favourite', () async {
      final repo = DemoRideRepository();
      final me = testUser('u-me', 'Me');
      final other = testUser('u-other', 'Other');
      repo.users[me.id] = me;
      repo.users[other.id] = other;

      expect(await repo.favorites(me.id), isEmpty);
      expect(
        await repo.toggleFavorite(userId: me.id, targetId: other.id),
        isTrue,
      );
      expect(
        (await repo.favorites(me.id)).map((u) => u.id).toList(),
        [other.id],
      );
      expect(
        await repo.toggleFavorite(userId: me.id, targetId: other.id),
        isFalse,
      );
      expect(await repo.favorites(me.id), isEmpty);
    });

    test('you cannot favourite yourself', () async {
      final repo = DemoRideRepository();
      final me = testUser('u-me', 'Me');
      repo.users[me.id] = me;
      expect(
        () => repo.toggleFavorite(userId: me.id, targetId: me.id),
        throwsStateError,
      );
    });
  });

  group('reviews', () {    test('one review per ride per reviewer, only for matched rides', () async {
      final repo = DemoRideRepository();
      final poster = testUser('u-a', 'Ayesha');
      final rider = testUser('u-b', 'Bilal');
      final stranger = testUser('u-c', 'Sara');
      repo.users[poster.id] = poster;
      repo.users[rider.id] = rider;
      repo.users[stranger.id] = stranger;
      final status = await repo.postStatus(draft(userId: poster.id));
      final req = await repo.requestToJoin(
        rideStatusId: status.id,
        requesterId: rider.id,
      );
      await repo.respondToRequest(
        requestId: req.id,
        posterId: poster.id,
        accept: true,
      );
      final review = await repo.submitReview(
        Review(
          id: '',
          rideStatusId: status.id,
          fromUserId: rider.id,
          toUserId: poster.id,
          rating: 5,
          comment: 'Great trip.',
          createdAt: DateTime.now(),
        ),
      );
      expect(review.rating, 5);
      final updated = await repo.getUser(poster.id);
      expect(updated!.rating, 5.0);
      expect(updated.ratingCount, 1);
      // Duplicate review refused.
      expect(
        () => repo.submitReview(
          Review(
            id: '',
            rideStatusId: status.id,
            fromUserId: rider.id,
            toUserId: poster.id,
            rating: 4,
            createdAt: DateTime.now(),
          ),
        ),
        throwsStateError,
      );
      // Stranger (never on the trip) cannot review.
      expect(
        () => repo.submitReview(
          Review(
            id: '',
            rideStatusId: status.id,
            fromUserId: stranger.id,
            toUserId: poster.id,
            rating: 1,
            createdAt: DateTime.now(),
          ),
        ),
        throwsStateError,
      );
    });
  });
}
