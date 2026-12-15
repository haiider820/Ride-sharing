import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'data/api_client.dart';
import 'data/api_repository.dart';
import 'data/demo_seed.dart';
import 'data/extras_repository.dart';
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

final sessionStoreProvider = Provider<SessionStore>((ref) => SessionStore());

/// Light theme switch (off = the default dark theme). Persisted in secure
/// storage and restored on launch.
final lightThemeProvider = StateProvider<bool>((ref) => false);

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

/// Live feed: only active, unexpired statuses; blocked users filtered out
/// in the repository. Refreshes when the filter changes.
final feedProvider = FutureProvider<List<RideStatus>>((ref) async {
  final filter = ref.watch(feedFilterProvider);
  final repo = ref.watch(rideRepoProvider);
  final me = ref.watch(authProvider);
  return repo.feed(
    destinationQuery: filter.destinationQuery,
    originQuery: filter.originQuery,
    from: filter.from,
    to: filter.to,
    packageOkOnly: filter.packageOkOnly,
    viewerId: me?.id,
  );
});

/// Refresh trigger for request lists / chats after an action.
final refreshTickProvider = StateProvider<int>((ref) => 0);

/// Lightweight poll trigger: the 20-second background poll bumps only
/// this, so badges update without reloading lists or wiping forms.
final badgeTickProvider = StateProvider<int>((ref) => 0);

void bumpRefresh(WidgetRef ref) {
  ref.read(refreshTickProvider.notifier).state++;
}

void bumpBadges(WidgetRef ref) {
  ref.read(badgeTickProvider.notifier).state++;
}

final incomingRequestsProvider = FutureProvider<List<RideRequest>>((ref) async {
  ref.watch(refreshTickProvider);
  final me = ref.watch(authProvider);
  if (me == null) return [];
  return ref.watch(rideRepoProvider).incomingRequests(me.id);
});

final sentRequestsProvider = FutureProvider<List<RideRequest>>((ref) async {
  ref.watch(refreshTickProvider);
  final me = ref.watch(authProvider);
  if (me == null) return [];
  return ref.watch(rideRepoProvider).sentRequests(me.id);
});

final chatThreadsProvider = FutureProvider<List<ChatThread>>((ref) async {
  ref.watch(refreshTickProvider);
  final me = ref.watch(authProvider);
  if (me == null) return [];
  return ref.watch(chatRepoProvider).threadsForUser(me.id);
});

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

/// Statuses I posted (active and history).
final myStatusesProvider = FutureProvider<List<RideStatus>>((ref) async {
  ref.watch(refreshTickProvider);
  final me = ref.watch(authProvider);
  if (me == null) return [];
  return ref.watch(rideRepoProvider).myStatuses(me.id);
});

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
/// previous thread on screen instead of flashing a skeleton.
final chatThreadForRideProvider = FutureProvider.family<ChatThread?, String>((
  ref,
  rideStatusId,
) async {
  ref.watch(refreshTickProvider);
  final me = ref.watch(authProvider);
  if (me == null) return null;
  return ref.watch(chatRepoProvider).threadForRide(rideStatusId, me.id);
});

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
