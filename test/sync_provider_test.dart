import 'package:co_ride/data/demo_seed.dart';
import 'package:co_ride/data/repositories.dart';
import 'package:co_ride/data/session_store.dart';
import 'package:co_ride/models/models.dart';
import 'package:co_ride/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Counts feed reads so a test can prove the poll actually re-fetches, and
/// can fail after the first read to simulate a dropped connection.
class _CountingRepo extends DemoRideRepository {
  int feedCalls = 0;
  bool failAfterFirst = false;

  @override
  Future<List<RideStatus>> feed({
    String? destinationQuery,
    String? originQuery,
    DateTime? from,
    DateTime? to,
    bool packageOkOnly = false,
    String? viewerId,
  }) {
    feedCalls++;
    if (failAfterFirst && feedCalls > 1) {
      throw StateError('offline');
    }
    return super.feed(
      destinationQuery: destinationQuery,
      originQuery: originQuery,
      from: from,
      to: to,
      packageOkOnly: packageOkOnly,
      viewerId: viewerId,
    );
  }
}

_CountingRepo _repo() => _CountingRepo();

ProviderContainer _container(_CountingRepo repo) {
  final user = seededDemoRepo().users['u-ayesha']!;
  final container = ProviderContainer(
    overrides: [
      rideRepoProvider.overrideWithValue(repo),
      authProvider.overrideWith((ref) {
        final notifier = AuthNotifier(
          DemoAuthRepository(repo, SessionStore()),
        );
        notifier.state = user;
        return notifier;
      }),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

void main() {
  test('feed refreshes on the background poll tick', () async {
    final repo = _repo();
    final container = _container(repo);

    await container.read(feedProvider.future);
    final before = repo.feedCalls;

    // This is exactly what the 8-second foreground poll does on another
    // phone: a status posted elsewhere must show without pull-to-refresh.
    await container.read(feedProvider.notifier).refreshQuietly();
    await container.read(feedProvider.future);

    expect(repo.feedCalls, before + 1);
  });

  test('a quiet poll refresh never exposes a loading state', () async {
    final repo = _repo();
    final container = _container(repo);
    await container.read(feedProvider.future);

    final seen = <AsyncValue<List<RideStatus>>>[];
    final sub = container.listen(
      feedProvider,
      (_, next) => seen.add(next),
    );
    addTearDown(sub.close);

    await container.read(feedProvider.notifier).refreshQuietly();

    // The whole point of AsyncNotifier + refreshQuietly: the UI only ever
    // sees the previous data until the new data is ready.
    expect(seen.where((value) => value.isLoading), isEmpty);
    expect(seen.last.hasValue, isTrue);
  });

  test('a failed poll keeps the last good data on screen', () async {
    final repo = _repo();
    final container = _container(repo);
    final initial = await container.read(feedProvider.future);

    repo.failAfterFirst = true;
    await container.read(feedProvider.notifier).refreshQuietly();

    final state = container.read(feedProvider);
    expect(state.hasValue, isTrue);
    expect(state.value, initial);
    expect(state.hasError, isFalse);
  });
}
