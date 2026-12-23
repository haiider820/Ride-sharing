import 'package:co_ride/data/demo_seed.dart';
import 'package:co_ride/data/repositories.dart';
import 'package:co_ride/data/session_store.dart';
import 'package:co_ride/models/models.dart';
import 'package:co_ride/providers.dart';
import 'package:co_ride/screens/home.dart';
import 'package:co_ride/theme/co_ride_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:haider_ui/haider_ui.dart';

Widget _app({
  required DemoRideRepository repo,
  required AppUser user,
}) {
  return ProviderScope(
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
    child: HaiderScope.palette(
      palette: CoRidePalette.palette,
      child: MaterialApp(
        theme: CoRidePalette.theme,
        home: const HomeShell(),
      ),
    ),
  );
}

void main() {
  testWidgets('feed shows seeded statuses with ride-type badges',
      (tester) async {
    final repo = seededDemoRepo();
    final user = repo.users['u-ayesha']!;
    await tester.pumpWidget(_app(repo: repo, user: user));
    await tester.pumpAndSettle();
    // The first visible card (soonest departure) is the Karachi–Hyderabad
    // status. ListView builds lazily, so off-screen cards are not in the
    // tree — assert on what is visible.
    expect(find.textContaining('Hyderabad'), findsWidgets);
    // Every status card carries the Ride Share badge at the top.
    expect(find.text('Ride Share'), findsWidgets);
    // A poster willing to carry a package shows the Package OK indicator.
    expect(find.text('Package OK'), findsWidgets);
  });

  testWidgets('post button is locked for an incomplete profile',
      (tester) async {
    final repo = seededDemoRepo();
    final incomplete = AppUser(
      id: 'u-new',
      name: 'Traveller',
      phone: '03011111111',
      createdAt: DateTime.now(),
    );
    repo.users[incomplete.id] = incomplete;
    await tester.pumpWidget(_app(repo: repo, user: incomplete));
    await tester.pumpAndSettle();
    expect(find.text('Post a status (locked)'), findsOneWidget);
    expect(find.text('Finish your profile'), findsOneWidget);
    expect(
      find.textContaining('Add a name, city, photo and bio'),
      findsOneWidget,
    );
  });

  testWidgets('post button is unlocked for a complete profile',
      (tester) async {
    final repo = seededDemoRepo();
    final user = repo.users['u-ayesha']!;
    await tester.pumpWidget(_app(repo: repo, user: user));
    await tester.pumpAndSettle();
    expect(find.text('Post a status'), findsOneWidget);
    expect(find.text('Post a status (locked)'), findsNothing);
  });
}
