import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:haider_ui/haider_ui.dart';

import '../core/location.dart';
import '../models/models.dart';
import '../providers.dart';

bool driverCanPost(AppUser? me) =>
    me != null &&
    (me.isDriverVerified || me.driverStatus == DriverStatus.approved);

/// Posting a ride is for approved drivers only.
bool canPostRides(WidgetRef ref) => driverCanPost(ref.read(authProvider));

/// Gate in front of every "post a ride" entry point: approved drivers pass,
/// everyone else gets an iOS-style prompt that leads straight to the
/// Driver centre (where verification takes about two minutes).
Future<bool> ensureCanPostRide(BuildContext context, WidgetRef ref) async {
  if (canPostRides(ref)) return true;
  final go = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      icon: Icon(CupertinoIcons.checkmark_shield_fill, color: context.haider.primary),
      title: const Text('Get verified to post rides'),
      content: const Text(
        'Only verified drivers can post a ride. Get verified in 2 minutes '
        'and start sharing your trips.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Not now'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Open Driver centre'),
        ),
      ],
    ),
  );
  if (go == true && context.mounted) {
    Navigator.pushNamed(context, '/driver');
  }
  return false;
}

/// Before going online: say exactly what going live exposes.
Future<bool> confirmGoLive(BuildContext context) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      icon: Icon(CupertinoIcons.dot_radiowaves_left_right, color: context.haider.primary),
      title: const Text('Go live as a driver?'),
      content: const Text(
        'You are going live as a driver. Anyone nearby can see your '
        'location and send you ride requests while you stay online.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Not now'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Go live'),
        ),
      ],
    ),
  );
  return ok == true;
}

/// A finished ride takes the driver out of driver mode on the server. Offer
/// to go back online right away so they keep receiving requests.
Future<void> offerGoOnlineAfterRide(
  BuildContext context,
  WidgetRef ref,
) async {
  if (!context.mounted) return;
  final me = ref.read(authProvider);
  if (!driverCanPost(me)) return;
  final online = ref.read(myPresenceProvider).valueOrNull?.online ?? false;
  if (online) return;
  final go = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      icon: Icon(CupertinoIcons.car_fill, color: context.haider.primary),
      title: const Text('Turn driver mode back on?'),
      content: const Text(
        'The ride is finished and you are offline. Go online again to '
        'receive new ride requests.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Not now'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Go online'),
        ),
      ],
    ),
  );
  if (go != true || !context.mounted) return;
  final pos = await currentPosition();
  if (pos == null) {
    if (context.mounted) {
      HaiderToast.show(
        context,
        'Turn on GPS to go online.',
        kind: HaiderStatusKind.warning,
      );
    }
    return;
  }
  try {
    await ref.read(myPresenceProvider.notifier).goOnline(
          lat: pos.latitude,
          lng: pos.longitude,
          vehicleType: me?.vehicleType ?? 'car',
          seatsAvailable: 3,
        );
    if (context.mounted) {
      HaiderToast.show(
        context,
        'You are online again.',
        kind: HaiderStatusKind.success,
      );
    }
  } catch (e) {
    if (context.mounted) {
      HaiderToast.show(
        context,
        e.toString().replaceFirst('ApiException: ', ''),
        kind: HaiderStatusKind.danger,
      );
    }
  }
}
