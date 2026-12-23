import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'data/api_client.dart';
import 'data/api_repository.dart';
import 'data/demo_seed.dart';
import 'data/extras_repository.dart';
import 'data/hail_repository.dart';
import 'data/repositories.dart';
import 'data/session_store.dart';
import 'models/models.dart';

/// Backend selection. The real backend is the API server (see
/// backend/): pass its URL with --dart-define API_BASE_URL=...
/// With no URL the app runs on the seeded demo backend (labelled
/// demo-only) so the UI runs on the VM with no server.
const apiBaseUrl = String.fromEnvironment('API_BASE_URL', defaultValue: '');

final isApiModeProvider = Provider<bool>((ref) => apiBaseUrl.isNotEmpty);

final apiClientProvider = Provider<ApiClient>((ref) {
  return ApiClient(
    baseUrl: apiBaseUrl,
    session: ref.watch(sessionStoreProvider),
  );
});

/// Seeded demo backend (demo-only — the real path is the CO-Ride API).
final demoRideRepoProvider = Provider<DemoRideRepository>((ref) {
  return seededDemoRepo();
});

final demoChatRepoProvider = Provider<DemoChatRepository>((ref) {
  return DemoChatRepository(ref.watch(demoRideRepoProvider));
});

final demoExtrasRepoProvider = Provider<DemoExtrasRepository>((ref) {
  return DemoExtrasRepository(ref.watch(demoRideRepoProvider));
});

final rideRepoProvider = Provider<RideRepository>((ref) {
  if (ref.watch(isApiModeProvider)) {
    return ApiRideRepository(ref.watch(apiClientProvider));
  }
  return ref.watch(demoRideRepoProvider);
});

final chatRepoProvider = Provider<ChatRepository>((ref) {
  if (ref.watch(isApiModeProvider)) {
    return ApiChatRepository(ref.watch(apiClientProvider));
  }
  return ref.watch(demoChatRepoProvider);
});

final extrasRepoProvider = Provider<ExtrasRepository>((ref) {
  if (ref.watch(isApiModeProvider)) {
    return ApiExtrasRepository(ref.watch(apiClientProvider));
  }
  return ref.watch(demoExtrasRepoProvider);
});

/// Ride-now (driver presence + hail bidding). The demo version stays local.
final hailRepoProvider = Provider<HailRepository>((ref) {
  if (ref.watch(isApiModeProvider)) {
    return ApiHailRepository(ref.watch(apiClientProvider));
  }
  return DemoHailRepository(
    ref.watch(demoRideRepoProvider),
    () => ref.read(authProvider),
  );
});

final sessionStoreProvider = Provider<SessionStore>((ref) => SessionStore());

/// Light theme switch (off = the default dark theme). Persisted in secure
/// storage and restored on launch.
final lightThemeProvider = StateProvider<bool>((ref) => true);

final authRepoProvider = Provider<AuthRepository>((ref) {
  if (ref.watch(isApiModeProvider)) {
    return ApiAuthRepository(
      ref.watch(apiClientProvider),
      ref.watch(sessionStoreProvider),
    );
  }
  return DemoAuthRepository(
    ref.watch(demoRideRepoProvider),
    ref.watch(sessionStoreProvider),
  );
});

/// Signed-in user. Null = signed out (show login).
class AuthNotifier extends StateNotifier<AppUser?> {
  AuthNotifier(this._auth) : super(null);

  final AuthRepository _auth;

  Future<void> restore() async {
    state = await _auth.currentUser();
  }

  Future<void> signIn(AppUser user) async {
    state = user;
  }

  Future<void> signOut() async {
    await _auth.signOut();
    state = null;
  }

  Future<void> updateProfile(AppUser user) async {
    state = await _auth.updateProfile(user);
  }

  /// Re-read the signed-in account (driver verification, wallet, etc.)
  /// without signing out.
  Future<void> refresh() async {
    final current = await _auth.currentUser();
    if (current != null) state = current;
  }
}

final authProvider = StateNotifierProvider<AuthNotifier, AppUser?>((ref) {
  return AuthNotifier(ref.watch(authRepoProvider));
});

/// Feed filters (destination / origin city search, date window, sort).
class FeedFilter {
  const FeedFilter({
    this.destinationQuery = '',
    this.originQuery = '',
    this.from,
    this.to,
    this.sortByDistance = false,
    this.packageOkOnly = false,
  });

  final String destinationQuery;
  final String originQuery;
  final DateTime? from;
  final DateTime? to;
  final bool sortByDistance;

  /// True = only statuses whose poster is willing to carry a package.
  final bool packageOkOnly;

  FeedFilter copyWith({
    String? destinationQuery,
    String? originQuery,
    DateTime? from,
    DateTime? to,
    bool? sortByDistance,
    bool? packageOkOnly,
  }) => FeedFilter(
    destinationQuery: destinationQuery ?? this.destinationQuery,
    originQuery: originQuery ?? this.originQuery,
    from: from ?? this.from,
    to: to ?? this.to,
    sortByDistance: sortByDistance ?? this.sortByDistance,
    packageOkOnly: packageOkOnly ?? this.packageOkOnly,
  );
}

final feedFilterProvider = StateProvider<FeedFilter>(
  (ref) => const FeedFilter(),
);

/// Shared behaviour for every provider the poll refreshes: a poll tick must
/// never put the provider into a loading state, otherwise each list on
/// screen flashes a skeleton every eight seconds. [refreshQuietly] swaps in
/// the new data only once it has arrived, and leaves the last good data on
/// screen if the request fails (a transient outage is not a blank list).
mixin QuietRefresh<T> on AsyncNotifier<T> {
  /// The actual fetch. Read-only: no reactive `watch` calls here, because
  /// this runs from the poll timer as well as from [build].
  Future<T> loadQuietly();

  Future<void> refreshQuietly() =>
      quietRefresh(loadQuietly, (next) => state = AsyncData(next));
}

/// Shared [QuietRefresh.refreshQuietly] body for the family notifiers,
/// whose base class cannot use the mixin above.
Future<void> quietRefresh<T>(
  Future<T> Function() load,
  void Function(T) set,
) async {
  try {
    set(await load());
  } catch (_) {
    // Keep the previous value: a failed poll is silent.
  }
}

/// Live feed: only active, unexpired statuses; blocked users filtered out
/// in the repository. Rebuilds when the filter or the signed-in account
/// changes; the poll refreshes it through [FeedNotifier.refreshQuietly] so
/// there is never a loading flash.
class FeedNotifier extends AsyncNotifier<List<RideStatus>>
    with QuietRefresh<List<RideStatus>> {
  @override
  Future<List<RideStatus>> build() {
    ref.watch(feedFilterProvider);
    ref.watch(authProvider);
    return loadQuietly();
  }

  @override
  Future<List<RideStatus>> loadQuietly() {
    final me = ref.read(authProvider);
    if (me == null) return Future.value(const <RideStatus>[]);
    final filter = ref.read(feedFilterProvider);
    return ref.read(rideRepoProvider).feed(
      destinationQuery: filter.destinationQuery,
      originQuery: filter.originQuery,
      from: filter.from,
      to: filter.to,
      packageOkOnly: filter.packageOkOnly,
      viewerId: me.id,
    );
  }
}

final feedProvider =
    AsyncNotifierProvider<FeedNotifier, List<RideStatus>>(FeedNotifier.new);

/// One user's profile. The poll refreshes it quietly through the profile
/// screen, so a new review or rating shows without restarting the app and
/// without blanking the page. Local actions bump [refreshTickProvider].
class UserProfileNotifier extends FamilyAsyncNotifier<AppUser?, String> {
  late String _id;

  @override
  Future<AppUser?> build(String arg) {
    _id = arg;
    ref.watch(refreshTickProvider);
    return loadQuietly();
  }

  Future<AppUser?> loadQuietly() {
    return ref.read(rideRepoProvider).getUser(_id);
  }

  Future<void> refreshQuietly() =>
      quietRefresh(loadQuietly, (next) => state = AsyncData(next));
}

final userProfileProvider =
    AsyncNotifierProviderFamily<UserProfileNotifier, AppUser?, String>(
  UserProfileNotifier.new,
);

/// Reviews shown on a profile. Poll-driven quiet refresh, so a review
/// written on another phone appears without the list blinking or briefly
/// claiming there are no reviews.
class ReviewsNotifier extends FamilyAsyncNotifier<List<Review>, String> {
  late String _userId;

  @override
  Future<List<Review>> build(String arg) {
    _userId = arg;
    ref.watch(refreshTickProvider);
    return loadQuietly();
  }

  Future<List<Review>> loadQuietly() {
    return ref.read(rideRepoProvider).reviewsForUser(_userId);
  }

  Future<void> refreshQuietly() =>
      quietRefresh(loadQuietly, (next) => state = AsyncData(next));
}

final reviewsForUserProvider =
    AsyncNotifierProviderFamily<ReviewsNotifier, List<Review>, String>(
  ReviewsNotifier.new,
);

/// Favourite riders/drivers, shared by the profile screen and offer cards.
class FavoritesNotifier extends AsyncNotifier<List<AppUser>>
    with QuietRefresh<List<AppUser>> {
  @override
  Future<List<AppUser>> build() {
    ref.watch(authProvider);
    return loadQuietly();
  }

  @override
  Future<List<AppUser>> loadQuietly() {
    final me = ref.read(authProvider);
    if (me == null) return Future.value(const <AppUser>[]);
    return ref.read(rideRepoProvider).favorites(me.id);
  }

  /// Adds or removes [targetId]; returns true when it is now a favourite.
  Future<bool> toggle(String targetId) async {
    final me = ref.read(authProvider);
    if (me == null) return false;
    final added = await ref
        .read(rideRepoProvider)
        .toggleFavorite(userId: me.id, targetId: targetId);
    await refreshQuietly();
    return added;
  }

  bool contains(String id) =>
      state.valueOrNull?.any((u) => u.id == id) ?? false;
}

final favoritesProvider =
    AsyncNotifierProvider<FavoritesNotifier, List<AppUser>>(
  FavoritesNotifier.new,
);

/// Driver-mode presence, shared by the home header button and Ride now.
class MyPresenceNotifier extends AsyncNotifier<DriverPresence?>
    with QuietRefresh<DriverPresence?> {
  @override
  Future<DriverPresence?> build() {
    ref.watch(authProvider);
    return loadQuietly();
  }

  @override
  Future<DriverPresence?> loadQuietly() =>
      ref.read(hailRepoProvider).myPresence();

  bool get isOnline => state.valueOrNull?.online ?? false;

  Future<void> goOnline({
    required double lat,
    required double lng,
    String vehicleType = 'car',
    int seatsAvailable = 1,
  }) async {
    await ref.read(hailRepoProvider).goOnline(
          lat: lat,
          lng: lng,
          vehicleType: vehicleType,
          seatsAvailable: seatsAvailable,
        );
    await refreshQuietly();
  }

  Future<void> goOffline() async {
    await ref.read(hailRepoProvider).goOffline();
    await refreshQuietly();
  }
}

final myPresenceProvider =
    AsyncNotifierProvider<MyPresenceNotifier, DriverPresence?>(
  MyPresenceNotifier.new,
);

/// Ride-now requests near an online driver. Kept alive at the shell level so
/// the request popup can appear on any screen, not only inside Ride now.
class NearbyHailsNotifier extends AsyncNotifier<List<HailRequest>>
    with QuietRefresh<List<HailRequest>> {
  @override
  Future<List<HailRequest>> build() {
    ref.watch(authProvider);
    ref.watch(myPresenceProvider);
    return loadQuietly();
  }

  @override
  Future<List<HailRequest>> loadQuietly() {
    final me = ref.read(authProvider);
    final online = ref.read(myPresenceProvider).valueOrNull?.online ?? false;
    if (me == null || !online) return Future.value(const <HailRequest>[]);
    return ref.read(hailRepoProvider).nearbyHails();
  }
}

final nearbyHailsProvider =
    AsyncNotifierProvider<NearbyHailsNotifier, List<HailRequest>>(
  NearbyHailsNotifier.new,
);

/// The rider's live ride-now request, kept alive so bid popups can appear
/// anywhere - including after going back to the home screen.
class MyHailNotifier extends AsyncNotifier<HailRequest?>
    with QuietRefresh<HailRequest?> {
  @override
  Future<HailRequest?> build() {
    ref.watch(authProvider);
    return loadQuietly();
  }

  @override
  Future<HailRequest?> loadQuietly() {
    final me = ref.read(authProvider);
    if (me == null) return Future.value(null);
    return ref.read(hailRepoProvider).myHail();
  }

  Future<HailMatch> acceptBid(String bidId) async {
    final match = await ref.read(hailRepoProvider).acceptBid(bidId);
    await refreshQuietly();
    return match;
  }

  Future<void> updateFare(double fare) async {
    final hail = state.valueOrNull;
    if (hail == null) return;
    await ref.read(hailRepoProvider).updateHailFare(hail.id, fare);
    await refreshQuietly();
  }
}

final myHailProvider =
    AsyncNotifierProvider<MyHailNotifier, HailRequest?>(MyHailNotifier.new);

/// Trusted emergency contacts (max 5), shared by the Safety screen and the
/// SOS share dialog.
class EmergencyContactsNotifier
    extends AsyncNotifier<List<EmergencyContact>>
    with QuietRefresh<List<EmergencyContact>> {
  @override
  Future<List<EmergencyContact>> build() {
    ref.watch(authProvider);
    return loadQuietly();
  }

  @override
  Future<List<EmergencyContact>> loadQuietly() {
    final me = ref.read(authProvider);
    if (me == null) return Future.value(const <EmergencyContact>[]);
    return ref.read(extrasRepoProvider).emergencyContacts();
  }

  Future<void> add({
    required String name,
    required String phone,
    String relation = '',
  }) async {
    await ref.read(extrasRepoProvider).addEmergencyContact(
          name: name,
          phone: phone,
          relation: relation,
        );
    await refreshQuietly();
  }

  Future<void> remove(String id) async {
    await ref.read(extrasRepoProvider).removeEmergencyContact(id);
    await refreshQuietly();
  }
}

final emergencyContactsProvider =
    AsyncNotifierProvider<EmergencyContactsNotifier, List<EmergencyContact>>(
  EmergencyContactsNotifier.new,
);

/// Refresh trigger for request lists / chats after an action.
final refreshTickProvider = StateProvider<int>((ref) => 0);

/// Background poll trigger. The 8-second foreground poll bumps this, which
/// re-reads the lightweight counts and lets open screens quietly re-read
/// their own detail. Providers converted to AsyncNotifier are refreshed
/// directly through `refreshQuietly()` instead, so the poll never puts them
/// into a loading state.
final badgeTickProvider = StateProvider<int>((ref) => 0);

void bumpRefresh(WidgetRef ref) {
  ref.read(refreshTickProvider.notifier).state++;
  // The converted providers no longer watch a tick (that is what removed
  // the flash), so a local action asks them to re-read directly - the same
  // path the poll uses, never a loading state. Only providers already on
  // screen are touched; the rest fetch fresh when first opened.
  if (ref.exists(feedProvider)) {
    ref.read(feedProvider.notifier).refreshQuietly();
  }
  if (ref.exists(incomingRequestsProvider)) {
    ref.read(incomingRequestsProvider.notifier).refreshQuietly();
  }
  if (ref.exists(sentRequestsProvider)) {
    ref.read(sentRequestsProvider.notifier).refreshQuietly();
  }
  if (ref.exists(chatThreadsProvider)) {
    ref.read(chatThreadsProvider.notifier).refreshQuietly();
  }
  if (ref.exists(myStatusesProvider)) {
    ref.read(myStatusesProvider.notifier).refreshQuietly();
  }
}

void bumpBadges(WidgetRef ref) {
  ref.read(badgeTickProvider.notifier).state++;
}

class IncomingRequestsNotifier extends AsyncNotifier<List<RideRequest>>
    with QuietRefresh<List<RideRequest>> {
  @override
  Future<List<RideRequest>> build() {
    ref.watch(authProvider);
    return loadQuietly();
  }

  @override
  Future<List<RideRequest>> loadQuietly() {
    final me = ref.read(authProvider);
    if (me == null) return Future.value(const <RideRequest>[]);
    return ref.read(rideRepoProvider).incomingRequests(me.id);
  }
}

final incomingRequestsProvider =
    AsyncNotifierProvider<IncomingRequestsNotifier, List<RideRequest>>(
  IncomingRequestsNotifier.new,
);

class SentRequestsNotifier extends AsyncNotifier<List<RideRequest>>
    with QuietRefresh<List<RideRequest>> {
  @override
  Future<List<RideRequest>> build() {
    ref.watch(authProvider);
    return loadQuietly();
  }

  @override
  Future<List<RideRequest>> loadQuietly() {
    final me = ref.read(authProvider);
    if (me == null) return Future.value(const <RideRequest>[]);
    return ref.read(rideRepoProvider).sentRequests(me.id);
  }
}

final sentRequestsProvider =
    AsyncNotifierProvider<SentRequestsNotifier, List<RideRequest>>(
  SentRequestsNotifier.new,
);

class ChatThreadsNotifier extends AsyncNotifier<List<ChatThread>>
    with QuietRefresh<List<ChatThread>> {
  @override
  Future<List<ChatThread>> build() {
    ref.watch(authProvider);
    return loadQuietly();
  }

  @override
  Future<List<ChatThread>> loadQuietly() {
    final me = ref.read(authProvider);
    if (me == null) return Future.value(const <ChatThread>[]);
    return ref.read(chatRepoProvider).threadsForUser(me.id);
  }
}

final chatThreadsProvider =
    AsyncNotifierProvider<ChatThreadsNotifier, List<ChatThread>>(
  ChatThreadsNotifier.new,
);

/// Unread chat messages (the Chats tab badge).
final unreadChatsProvider = FutureProvider<int>((ref) async {
  ref.watch(refreshTickProvider);
  ref.watch(badgeTickProvider);
  final me = ref.watch(authProvider);
  if (me == null) return 0;
  return ref.watch(chatRepoProvider).unreadCount(me.id);
});

/// Pending incoming ride requests (the Requests tab badge). Fetches on
/// its own so the poll never invalidates the Requests list.
final pendingIncomingProvider = FutureProvider<int>((ref) async {
  ref.watch(refreshTickProvider);
  ref.watch(badgeTickProvider);
  final me = ref.watch(authProvider);
  if (me == null) return 0;
  final incoming = await ref.watch(rideRepoProvider).incomingRequests(me.id);
  return incoming.where((r) => r.status == RequestState.pending).length;
});

/// Accepted companion rides, refreshed by the lightweight badge poll.
/// Kept separate from the Requests list so the 20s poll never rebuilds
/// that screen (and never wipes anything).
final acceptedRideIdsProvider = FutureProvider<List<String>>((ref) async {
  ref.watch(refreshTickProvider);
  ref.watch(badgeTickProvider);
  final me = ref.watch(authProvider);
  if (me == null) return [];
  final sent = await ref.watch(rideRepoProvider).sentRequests(me.id);
  return sent
      .where((r) => r.status == RequestState.accepted && !r.isHistory)
      .map((r) => r.rideStatusId)
      .toList();
});

/// Completed rides I joined as a companion and have not reviewed yet. The
/// home shell congratulates me and offers an optional review - never
/// forced: the dialog can simply be dismissed.
final unratedCompletedRidesProvider =
    FutureProvider<List<RideRequest>>((ref) async {
  ref.watch(badgeTickProvider);
  final me = ref.watch(authProvider);
  if (me == null) return [];
  final repo = ref.watch(rideRepoProvider);
  final sent = await repo.sentRequests(me.id);
  final out = <RideRequest>[];
  for (final request in sent) {
    if (request.status != RequestState.accepted) continue;
    final status = await repo.getStatus(request.rideStatusId);
    if (status == null) continue;
    if (status.effectiveStateAt(DateTime.now()) != RideStatusState.completed) {
      continue;
    }
    final reviews = await repo.reviewsForUser(status.userId);
    final already = reviews.any(
      (r) => r.rideStatusId == status.id && r.fromUserId == me.id,
    );
    if (!already) out.add(request);
  }
  return out;
});

/// Statuses I posted (active and history).
class MyStatusesNotifier extends AsyncNotifier<List<RideStatus>>
    with QuietRefresh<List<RideStatus>> {
  @override
  Future<List<RideStatus>> build() {
    ref.watch(authProvider);
    return loadQuietly();
  }

  @override
  Future<List<RideStatus>> loadQuietly() {
    final me = ref.read(authProvider);
    if (me == null) return Future.value(const <RideStatus>[]);
    return ref.read(rideRepoProvider).myStatuses(me.id);
  }
}

final myStatusesProvider =
    AsyncNotifierProvider<MyStatusesNotifier, List<RideStatus>>(
  MyStatusesNotifier.new,
);

/// Rides where this account is the driver (poster) or an accepted
/// companion. Their location is shared while the app is in the foreground,
/// so both sides can see each other on the live map even when the map
/// screen itself is closed.
final activeTrackingRideIdsProvider = Provider<List<String>>((ref) {
  final me = ref.watch(authProvider);
  if (me == null || me.isAdmin) return const [];
  final ids = <String>{};

  final mine =
      ref.watch(myStatusesProvider).valueOrNull ?? const <RideStatus>[];
  for (final status in mine) {
    if (status.state == RideStatusState.matched ||
        status.state == RideStatusState.full) {
      ids.add(status.id);
    }
  }

  final accepted =
      ref.watch(acceptedRideIdsProvider).valueOrNull ?? const <String>[];
  ids.addAll(accepted);
  return ids.toList();
});

/// Payments I made or received, used to mark a ride as already paid.
final myPaymentsProvider = FutureProvider<List<Payment>>((ref) async {
  ref.watch(refreshTickProvider);
  final me = ref.watch(authProvider);
  if (me == null) return [];
  return ref.watch(extrasRepoProvider).myPayments(userId: me.id);
});

/// The 1:1 chat for a ride, kept as a provider so refreshes keep the
/// previous thread on screen instead of flashing a skeleton. The chat
/// screen drives [refreshQuietly] from the poll; local sends bump
/// [refreshTickProvider].
class ChatThreadForRideNotifier
    extends FamilyAsyncNotifier<ChatThread?, String> {
  late String _rideStatusId;

  @override
  Future<ChatThread?> build(String arg) {
    _rideStatusId = arg;
    ref.watch(refreshTickProvider);
    return loadQuietly();
  }

  Future<ChatThread?> loadQuietly() {
    final me = ref.read(authProvider);
    if (me == null) return Future.value(null);
    return ref.read(chatRepoProvider).threadForRide(_rideStatusId, me.id);
  }

  Future<void> refreshQuietly() =>
      quietRefresh(loadQuietly, (next) => state = AsyncData(next));
}

final chatThreadForRideProvider =
    AsyncNotifierProviderFamily<ChatThreadForRideNotifier, ChatThread?, String>(
  ChatThreadForRideNotifier.new,
);

/// One ride, re-read by the trip screen on every poll without a loading
/// state. The screen calls [RideStatusNotifier.refreshQuietly]; local
/// actions bump [refreshTickProvider].
class RideStatusNotifier extends FamilyAsyncNotifier<RideStatus?, String> {
  late String _statusId;

  @override
  Future<RideStatus?> build(String arg) {
    _statusId = arg;
    ref.watch(refreshTickProvider);
    return loadQuietly();
  }

  Future<RideStatus?> loadQuietly() {
    return ref.read(rideRepoProvider).getStatus(_statusId);
  }

  Future<void> refreshQuietly() =>
      quietRefresh(loadQuietly, (next) => state = AsyncData(next));
}

final rideStatusProvider =
    AsyncNotifierProviderFamily<RideStatusNotifier, RideStatus?, String>(
  RideStatusNotifier.new,
);

// --- Rider/driver/safety/admin providers --------------------------------

final walletProvider = FutureProvider<Wallet>((ref) async {
  ref.watch(refreshTickProvider);
  final me = ref.watch(authProvider);
  if (me == null) return const Wallet(balance: 0);
  return ref.watch(extrasRepoProvider).wallet(userId: me.id);
});

/// Withdrawal requests this user filed; money moves only after an admin
/// approves one.
final myWithdrawalsProvider =
    FutureProvider<List<WithdrawalRequest>>((ref) async {
  ref.watch(refreshTickProvider);
  final me = ref.watch(authProvider);
  if (me == null) return [];
  return ref.watch(extrasRepoProvider).myWithdrawals(userId: me.id);
});

final driverProfileProvider = FutureProvider<DriverProfile>((ref) async {
  ref.watch(refreshTickProvider);
  final me = ref.watch(authProvider);
  if (me == null) {
    return const DriverProfile(
      driverStatus: DriverStatus.none,
      isDriverVerified: false,
    );
  }
  return ref.watch(extrasRepoProvider).driverProfile(userId: me.id);
});

final earningsProvider = FutureProvider<Earnings>((ref) async {
  ref.watch(refreshTickProvider);
  final me = ref.watch(authProvider);
  if (me == null) {
    return const Earnings(
      today: 0,
      week: 0,
      total: 0,
      tripsCompleted: 0,
      commissionPaid: 0,
    );
  }
  return ref.watch(extrasRepoProvider).earnings(userId: me.id);
});

final mySosProvider = FutureProvider<List<SosEvent>>((ref) async {
  ref.watch(refreshTickProvider);
  final me = ref.watch(authProvider);
  if (me == null) return [];
  return ref.watch(extrasRepoProvider).mySos(userId: me.id);
});

final adminStatsProvider = FutureProvider<AdminStats>((ref) async {
  ref.watch(refreshTickProvider);
  final me = ref.watch(authProvider);
  if (me == null || !me.isAdmin) {
    return const AdminStats(
      users: 0,
      drivers: 0,
      pendingDrivers: 0,
      suspended: 0,
      activeRides: 0,
      openReports: 0,
      openSos: 0,
      paymentsToday: 0,
      revenueTotal: 0,
    );
  }
  return ref.watch(extrasRepoProvider).adminStats();
});

final adminUsersProvider = FutureProvider<List<AppUser>>((ref) async {
  ref.watch(refreshTickProvider);
  final me = ref.watch(authProvider);
  if (me == null || !me.isAdmin) return [];
  return ref.watch(extrasRepoProvider).adminUsers();
});

/// Pending / approved / rejected / all, so the admin can actually see
/// verified drivers instead of only new requests.
final adminDriverFilterProvider = StateProvider<String>((ref) => 'pending');

final adminDriversProvider = FutureProvider<List<AppUser>>((ref) async {
  ref.watch(refreshTickProvider);
  final filter = ref.watch(adminDriverFilterProvider);
  final me = ref.watch(authProvider);
  if (me == null || !me.isAdmin) return [];
  return ref.watch(extrasRepoProvider).adminDrivers(status: filter);
});

/// Admin payout queue: withdrawals are verified here before money leaves a
/// wallet.
final adminWithdrawalFilterProvider = StateProvider<String>((ref) => 'pending');

final adminWithdrawalsProvider =
    FutureProvider<List<WithdrawalRequest>>((ref) async {
  ref.watch(refreshTickProvider);
  final filter = ref.watch(adminWithdrawalFilterProvider);
  final me = ref.watch(authProvider);
  if (me == null || !me.isAdmin) return [];
  return ref.watch(extrasRepoProvider).adminWithdrawals(status: filter);
});

final adminRidesFilterProvider = StateProvider<String>((ref) => 'all');

final adminRidesProvider = FutureProvider<List<RideStatus>>((ref) async {
  ref.watch(refreshTickProvider);
  final filter = ref.watch(adminRidesFilterProvider);
  final me = ref.watch(authProvider);
  if (me == null || !me.isAdmin) return [];
  return ref.watch(extrasRepoProvider).adminRides(status: filter);
});

final adminReportsProvider = FutureProvider<List<Report>>((ref) async {
  ref.watch(refreshTickProvider);
  final me = ref.watch(authProvider);
  if (me == null || !me.isAdmin) return [];
  return ref.watch(extrasRepoProvider).adminReports();
});

final adminSosProvider = FutureProvider<List<SosEvent>>((ref) async {
  ref.watch(refreshTickProvider);
  final me = ref.watch(authProvider);
  if (me == null || !me.isAdmin) return [];
  return ref.watch(extrasRepoProvider).adminSos();
});

final adminPaymentsProvider = FutureProvider<List<Payment>>((ref) async {
  ref.watch(refreshTickProvider);
  final me = ref.watch(authProvider);
  if (me == null || !me.isAdmin) return [];
  return ref.watch(extrasRepoProvider).adminPayments();
});

final adminFareRuleProvider = FutureProvider<FareRule>((ref) async {
  final me = ref.watch(authProvider);
  final repo = ref.watch(extrasRepoProvider);
  if (me == null || !me.isAdmin) return repo.fareRule();
  return repo.adminFares();
});
