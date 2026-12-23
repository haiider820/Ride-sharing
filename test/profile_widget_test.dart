import 'package:co_ride/data/demo_seed.dart';
import 'package:co_ride/data/repositories.dart';
import 'package:co_ride/data/session_store.dart';
import 'package:co_ride/models/models.dart';
import 'package:co_ride/providers.dart';
import 'package:co_ride/screens/profile.dart';
import 'package:co_ride/theme/co_ride_theme.dart';
import 'package:co_ride/widgets/common.dart';
import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:haider_ui/haider_ui.dart';

Widget _profileApp({
  required DemoRideRepository repo,
  required AppUser user,
  String? userId,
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
        home: ProfileScreen(userId: userId),
      ),
    ),
  );
}

void main() {
  testWidgets('admin profile is bare: no reviews, no rider options',
      (tester) async {
    final repo = seededDemoRepo();
    final admin = repo.users['u-admin']!;
    await tester.pumpWidget(
      _profileApp(repo: repo, user: admin, userId: admin.id),
    );
    await tester.pumpAndSettle();

    // No rider surface at all for an admin.
    expect(find.text('Reviews'), findsNothing);
    expect(find.text('No reviews yet.'), findsNothing);
    expect(find.text('Wallet'), findsNothing);
    expect(find.text('Driver centre'), findsNothing);
    expect(find.text('Safety & SOS'), findsNothing);
    // Log out moved into Settings.
    expect(find.text('Log out'), findsNothing);

    // Identity and its inline actions stay.
    expect(find.text('CO-Ride Admin'), findsOneWidget);
    expect(find.text('Edit profile'), findsOneWidget);
    expect(find.byIcon(CupertinoIcons.gear), findsOneWidget);
  });

  testWidgets('rider profile shows avatar first, photo upload and a reviews button',
      (tester) async {
    tester.view.physicalSize = const Size(500, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repo = seededDemoRepo();
    final rider = repo.users['u-ayesha']!;
    await tester.pumpWidget(
      _profileApp(repo: repo, user: rider, userId: rider.id),
    );
    await tester.pumpAndSettle();

    // Reviews live behind a button, not on the page itself.
    expect(find.textContaining('Reviews'), findsOneWidget);
    expect(find.text('No reviews yet.'), findsNothing);
    // The avatar uploader sits right under the picture.
    expect(find.text('Update photo'), findsOneWidget);
    // Rider utilities moved into Settings.
    expect(find.text('Wallet'), findsNothing);
    expect(find.text('Driver centre'), findsNothing);

    final avatarY = tester.getBottomLeft(find.byType(UserAvatar)).dy;
    final uploadY = tester.getTopLeft(find.text('Update photo')).dy;
    expect(uploadY, greaterThan(avatarY));
  });
}
