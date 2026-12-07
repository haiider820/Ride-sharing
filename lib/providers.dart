import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'data/api_client.dart';
import 'data/api_repository.dart';
import 'data/demo_seed.dart';
import 'data/repositories.dart';
import 'data/session_store.dart';
import 'models/models.dart';

/// Backend selection. The real backend is the FastAPI server (see
/// backend/): pass its URL with --dart-define API_BASE_URL=...
/// With no URL the app runs on the seeded demo backend (labelled
/// demo-only) so the UI runs on the VM with no server.
const apiBaseUrl = String.fromEnvironment(
  'API_BASE_URL',
  defaultValue: '',
);

final isApiModeProvider = Provider<bool>((ref) => apiBaseUrl.isNotEmpty);

final apiClientProvider = Provider<ApiClient>((ref) {
  return ApiClient(
    baseUrl: apiBaseUrl,
    session: ref.watch(sessionStoreProvider),
  );
});

/// Seeded demo backend (demo-only — the real path is the FastAPI API).
final demoRideRepoProvider = Provider<DemoRideRepository>((ref) {
  return seededDemoRepo();
});

final demoChatRepoProvider = Provider<DemoChatRepository>((ref) {
  return DemoChatRepository(ref.watch(demoRideRepoProvider));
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

final sessionStoreProvider = Provider<SessionStore>((ref) => SessionStore());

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
  }) =>
      FeedFilter(
        destinationQuery: destinationQuery ?? this.destinationQuery,
        originQuery: originQuery ?? this.originQuery,
        from: from ?? this.from,
        to: to ?? this.to,
        sortByDistance: sortByDistance ?? this.sortByDistance,
        packageOkOnly: packageOkOnly ?? this.packageOkOnly,
      );
}

final feedFilterProvider = StateProvider<FeedFilter>((ref) => const FeedFilter());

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

void bumpRefresh(WidgetRef ref) {
  ref.read(refreshTickProvider.notifier).state++;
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
