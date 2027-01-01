import 'dart:async';
import 'dart:math' show Random;

import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart'
    show CupertinoIcons, CupertinoSlidingSegmentedControl, CupertinoTabBar;
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:haider_ui/haider_ui.dart';
import 'package:latlong2/latlong.dart';

import '../core/geo_bounds.dart';
import '../core/location.dart';
import '../core/route_distance.dart';
import '../core/ws_client.dart';
import '../models/models.dart';
import '../providers.dart';
import '../widgets/common.dart';
import '../widgets/driver_gate.dart';
import '../widgets/fare_dialog.dart';
import '../widgets/live_dot.dart';
import '../widgets/money_stepper.dart';
import '../widgets/ride_mini_map.dart';
import '../widgets/ride_offers.dart';
import '../widgets/route_line.dart';
import 'admin.dart';
import 'chat.dart';
import 'place_picker.dart';
import 'profile.dart';
import 'status.dart';
import '../widgets/pill.dart';

/// Home shell: bottom tabs Home / My Rides / Requests / Chats / Profile.
/// The feed is the home tab; "Post a status" is the one primary button.
class HomeShell extends ConsumerStatefulWidget {
  const HomeShell({super.key});

  @override
  ConsumerState<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends ConsumerState<HomeShell>
    with WidgetsBindingObserver {
  int _tab = 0;
  Timer? _poll;

  /// Coalesces bursts of realtime events into one refresh. A single
  /// public event otherwise makes every connected client fire the full
  /// 5-12 request bundle in the same millisecond (thundering herd);
  /// 800ms + up to 700ms of jitter spreads that out without a delay a
  /// user can notice. Capped so a steady event stream cannot starve
  /// the refresh.
  Timer? _wsRefreshDebounce;
  DateTime? _wsRefreshFirstAt;
  final Random _jitter = Random();
  WsClient? _ws;
  bool _wsConnected = false;
  late final PageController _pageController;
  late final _LiveLocationTracker _tracker;

  /// Rides already congratulated in this session (the dialog is optional
  /// and must not nag on every rebuild).
  final Set<String> _promptedRides = {};
  bool _prompting = false;

  /// Offers already shown in the inDrive-style popup this session.
  final Set<String> _promptedOffers = {};
  bool _offerPrompting = false;

  /// Ride-now requests already shown to this driver, and the popup lock.
  final Set<String> _promptedHails = {};
  bool _hailPrompting = false;

  /// Bids already shown to this rider, and the popup lock.
  final Set<String> _promptedBids = {};
  bool _bidPrompting = false;

  /// Presence is a heartbeat; this keeps a driver online from any screen.
  DateTime _lastPresenceBeat = DateTime.fromMillisecondsSinceEpoch(0);

  /// Sent requests seen pending this session, so only a decline that
  /// happened while the app was open pops the "adjust fare" prompt.
  final Set<String> _seenPendingRequests = {};
  final Set<String> _promptedDeclines = {};
  bool _declinePrompting = false;

  /// A new pending offer on one of my rides pops up over whatever screen
  /// the driver is on, with Accept / Decline (inDrive-style bidding).
  /// Every offer is shown once; the Requests tab keeps the full list.
  void _maybePromptOffer() {
    if (_offerPrompting || _prompting) return;
    final me = ref.read(authProvider);
    if (me == null) return;
    final incoming =
        ref.watch(incomingRequestsProvider).valueOrNull ??
            const <RideRequest>[];
    RideRequest? next;
    for (final request in incoming) {
      if (request.status != RequestState.pending ||
          request.isHistory ||
          _promptedOffers.contains(request.id)) {
        continue;
      }
      // Best bid first: the highest fare is what the driver wants to see.
      final better = next == null ||
          (request.offerFare ?? -1) > (next.offerFare ?? -1) ||
          ((request.offerFare ?? -1) == (next.offerFare ?? -1) &&
              request.createdAt.isBefore(next.createdAt));
      if (better) next = request;
    }
    if (next == null) return;
    final offer = next;
    _promptedOffers.add(offer.id);
    _offerPrompting = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      try {
        final repo = ref.read(rideRepoProvider);
        final requester = await repo.getUser(offer.requesterId);
        final status = await repo.getStatus(offer.rideStatusId);
        if (!mounted || requester == null) return;
        final action = await showOfferPrompt(
          context,
          request: offer,
          status: status,
          requester: requester,
        );
        if (!mounted || action == null) return;
        if (action == OfferPromptAction.viewOffers) {
          setState(() => _tab = 2);
          if (_pageController.hasClients) {
            _pageController.animateToPage(
              2,
              duration: const Duration(milliseconds: 260),
              curve: Curves.easeOutCubic,
            );
          }
          return;
        }
        if (action != OfferPromptAction.accept &&
            action != OfferPromptAction.decline) {
          return;
        }
        final accept = action == OfferPromptAction.accept;
        try {
          await repo.respondToRequest(
            requestId: offer.id,
            posterId: me.id,
            accept: accept,
          );
          bumpRefresh(ref);
          if (mounted) {
            HaiderToast.show(
              context,
              accept ? 'Accepted — chat opened.' : 'Offer declined.',
              kind: accept
                  ? HaiderStatusKind.success
                  : HaiderStatusKind.neutral,
            );
          }
        } catch (e) {
          // Already accepted elsewhere or expired: re-read and move on.
          bumpRefresh(ref);
          if (mounted) {
            HaiderToast.show(
              context,
              e.toString().replaceFirst('ApiException: ', ''),
              kind: HaiderStatusKind.danger,
            );
          }
        }
      } finally {
        _offerPrompting = false;
      }
    });
  }

  /// When the poster declines (or the offer expires), the companion gets a
  /// prompt with the driver's fare and an editable offer to send again -
  /// instead of the decline silently disappearing.
  void _maybePromptDecline() {
    if (_declinePrompting || _offerPrompting || _prompting) return;
    final me = ref.read(authProvider);
    if (me == null) return;
    final sent =
        ref.watch(sentRequestsProvider).valueOrNull ?? const <RideRequest>[];
    for (final request in sent) {
      if (request.status == RequestState.pending) {
        _seenPendingRequests.add(request.id);
      }
    }
    RideRequest? next;
    for (final request in sent) {
      if ((request.status == RequestState.declined ||
              request.status == RequestState.expired) &&
          _seenPendingRequests.contains(request.id) &&
          !_promptedDeclines.contains(request.id)) {
        next = request;
        break;
      }
    }
    if (next == null) return;
    final declined = next;
    _promptedDeclines.add(declined.id);
    _declinePrompting = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      try {
        final repo = ref.read(rideRepoProvider);
        final status = await repo.getStatus(declined.rideStatusId);
        if (!mounted) return;
        final choice = await showDeclinedOfferPrompt(
          context,
          request: declined,
          status: status,
        );
        if (!mounted || choice == null) return;
        try {
          await repo.requestToJoin(
            rideStatusId: declined.rideStatusId,
            requesterId: me.id,
            message: declined.message,
            requestType: declined.requestType,
            packageDescription: declined.packageDescription,
            packageSize: declined.packageSize,
            packageWeightKg: declined.packageWeightKg,
            dropOffContact: declined.dropOffContact,
            offerFare: choice.fare,
            seats: declined.seats,
          );
          bumpRefresh(ref);
          if (mounted) {
            HaiderToast.show(
              context,
              'Request sent again.',
              kind: HaiderStatusKind.success,
            );
          }
        } catch (e) {
          if (mounted) {
            HaiderToast.show(
              context,
              e.toString().replaceFirst('ApiException: ', ''),
              kind: HaiderStatusKind.danger,
            );
          }
        }
      } finally {
        _declinePrompting = false;
      }
    });
  }

  /// Driver side, globally: a new ride-now request pops up over whatever
  /// screen the online driver is on, with the rider's fare and one-tap bid.
  void _maybePromptHail() {
    if (_hailPrompting || _offerPrompting || _prompting || _declinePrompting) {
      return;
    }
    final hails =
        ref.watch(nearbyHailsProvider).valueOrNull ?? const <HailRequest>[];
    HailRequest? next;
    for (final hail in hails) {
      if (!_promptedHails.contains(hail.id)) {
        next = hail;
        break;
      }
    }
    if (next == null) return;
    final hail = next;
    _promptedHails.add(hail.id);
    _hailPrompting = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      try {
        final action = await showGeneralDialog<String>(
          context: context,
          barrierDismissible: true,
          barrierLabel: 'Dismiss',
          barrierColor: Colors.black54,
          transitionDuration: const Duration(milliseconds: 240),
          pageBuilder: (context, _, __) => AlertDialog(
            icon: Icon(CupertinoIcons.car_fill, color: context.haider.primary),
            title: Text(
              'New ride request · '
              '${hail.offeredFare == null ? 'open fare' : 'Rs ${hail.offeredFare!.toStringAsFixed(0)}'}',
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (hail.originLat != null &&
                    hail.originLng != null &&
                    hail.destinationLat != null &&
                    hail.destinationLng != null) ...[
                  RideMiniMap(
                    from: LatLng(hail.originLat!, hail.originLng!),
                    to: LatLng(hail.destinationLat!, hail.destinationLng!),
                  ),
                  const SizedBox(height: HaiderSpacing.s12),
                ],
                Text(
                  '${hail.rider?.name ?? 'Rider'} · '
                  '${hail.rider != null && hail.rider!.ratingCount > 0 ? hail.rider!.rating.toStringAsFixed(1) : 'New'}',
                  style: HaiderText.body.copyWith(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: HaiderSpacing.s4),
                Text(
                  '${hail.originText} → ${hail.destinationText}',
                  style: HaiderText.small,
                ),
                const SizedBox(height: HaiderSpacing.s4),
                Text(
                  '${hail.seats} seat${hail.seats == 1 ? '' : 's'}'
                  '${hail.distanceKm == null ? '' : ' · ${hail.distanceKm!.toStringAsFixed(1)} km away'}',
                  style: HaiderText.small.copyWith(
                    color: context.haider.inkMuted,
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, 'skip'),
                child: const Text('Skip'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context, 'bid'),
                child: const Text('Place bid'),
              ),
            ],
          ),
          transitionBuilder: (context, animation, _, child) {
            final curved = CurvedAnimation(
              parent: animation,
              curve: Curves.easeOutCubic,
            );
            return FadeTransition(
              opacity: curved,
              child: ScaleTransition(
                scale: Tween<double>(begin: 0.92, end: 1).animate(curved),
                child: child,
              ),
            );
          },
        );
        if (!mounted || action != 'bid') return;
        final input = await _bidDialog(hail);
        if (input == null || !mounted) return;
        await ref.read(hailRepoProvider).placeBid(
              hailId: hail.id,
              fare: input.fare,
              message: input.message,
            );
        bumpRefresh(ref);
        if (mounted) {
          HaiderToast.show(
            context,
            'Bid sent to the rider.',
            kind: HaiderStatusKind.success,
          );
        }
      } catch (e) {
        if (mounted) {
          HaiderToast.show(
            context,
            e.toString().replaceFirst('ApiException: ', ''),
            kind: HaiderStatusKind.danger,
          );
        }
      } finally {
        _hailPrompting = false;
      }
    });
  }

  Future<({double? fare, String message})?> _bidDialog(HailRequest hail) async {
    final fare = TextEditingController(
      text: (hail.offeredFare ?? hail.fareEstimate ?? 0).toStringAsFixed(0),
    );
    final message = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Bid on ${hail.rider?.name ?? 'this request'}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            MoneyStepper(
              label: 'Your bid (Rs)',
              controller: fare,
              min: hail.fareMin,
              max: hail.fareMax,
            ),
            const SizedBox(height: HaiderSpacing.s12),
            HaiderTextField(
              label: 'Message (optional)',
              hint: 'I can reach in 10 minutes',
              controller: message,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Send bid'),
          ),
        ],
      ),
    );
    final result = ok == true
        ? (
            fare: double.tryParse(fare.text.trim()),
            message: message.text.trim(),
          )
        : null;
    fare.dispose();
    message.dispose();
    return result;
  }

  /// Rider side, globally: a new bid on my ride-now request pops up with
  /// Accept / Change fare / Later, even after I went back to Home.
  void _maybePromptBid() {
    if (_bidPrompting ||
        _hailPrompting ||
        _offerPrompting ||
        _prompting ||
        _declinePrompting) {
      return;
    }
    final hail = ref.watch(myHailProvider).valueOrNull;
    if (hail == null || !hail.isSearching) return;
    HailBid? next;
    for (final bid in hail.bids) {
      if (!_promptedBids.contains(bid.id)) {
        next = bid;
        break;
      }
    }
    if (next == null) return;
    final bid = next;
    _promptedBids.add(bid.id);
    _bidPrompting = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      try {
        final action = await _smoothDialog<String>(
          (context) => AlertDialog(
            icon: Icon(CupertinoIcons.person_fill, color: context.haider.primary),
            title: const Text('New bid'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (hail.originLat != null &&
                    hail.originLng != null &&
                    hail.destinationLat != null &&
                    hail.destinationLng != null) ...[
                  RideMiniMap(
                    from: LatLng(hail.originLat!, hail.originLng!),
                    to: LatLng(hail.destinationLat!, hail.destinationLng!),
                    height: 130,
                  ),
                  const SizedBox(height: HaiderSpacing.s12),
                ],
                Text(
                  bid.driver?.name ?? 'Driver',
                  style: HaiderText.body.copyWith(fontWeight: FontWeight.w600),
                ),
                Text(
                  bid.driver != null && bid.driver!.ratingCount > 0
                      ? '${bid.driver!.rating.toStringAsFixed(1)} · ${bid.driver!.tripCount} trips'
                      : 'New driver',
                  style: HaiderText.small.copyWith(
                    color: context.haider.inkMuted,
                  ),
                ),
                const SizedBox(height: HaiderSpacing.s8),
                Text(
                  'Their bid: ${bid.fare == null ? 'your fare' : 'Rs ${bid.fare!.toStringAsFixed(0)}'}',
                  style: HaiderText.section,
                ),
                if (bid.message.isNotEmpty)
                  Text(
                    bid.message,
                    style: HaiderText.small.copyWith(
                      color: context.haider.inkMuted,
                    ),
                  ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, 'later'),
                child: const Text('Later'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context, 'counter'),
                child: const Text('Change fare'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context, 'accept'),
                child: const Text('Accept'),
              ),
            ],
          ),
        );
        if (!mounted) return;
        if (action == 'counter') {
          final value = await showFareDialog(
            context,
            current: hail.offeredFare ?? hail.fareEstimate,
            min: hail.fareMin,
            max: hail.fareMax,
          );
          if (value != null) {
            await ref.read(myHailProvider.notifier).updateFare(value);
          }
        } else if (action == 'accept') {
          final match = await ref.read(myHailProvider.notifier).acceptBid(bid.id);
          bumpRefresh(ref);
          if (!mounted) return;
          await showDialog<void>(
            context: context,
            builder: (context) => AlertDialog(
              icon: Icon(
                CupertinoIcons.checkmark_circle_fill,
                color: context.haider.primary,
              ),
              title: Text('${bid.driver?.name ?? 'Driver'} is on the way'),
              content: const Text(
                'Chat is open to agree the exact pickup point.',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Later'),
                ),
                TextButton(
                  onPressed: () {
                    Navigator.pop(context);
                    Navigator.pushNamed(
                      context,
                      '/chat',
                      arguments: match.rideStatusId,
                    );
                  },
                  child: const Text('Open chat'),
                ),
              ],
            ),
          );
        }
      } catch (e) {
        if (mounted) {
          HaiderToast.show(
            context,
            e.toString().replaceFirst('ApiException: ', ''),
            kind: HaiderStatusKind.danger,
          );
        }
      } finally {
        _bidPrompting = false;
      }
    });
  }

  /// iOS-style popup with a smooth fade + scale.
  Future<T?> _smoothDialog<T>(WidgetBuilder builder) {
    return showGeneralDialog<T>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Dismiss',
      barrierColor: Colors.black54,
      transitionDuration: const Duration(milliseconds: 240),
      pageBuilder: (context, _, __) => builder(context),
      transitionBuilder: (context, animation, _, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
        );
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.92, end: 1).animate(curved),
            child: child,
          ),
        );
      },
    );
  }

  /// After a ride completes, the companion gets a congratulation and an
  /// OPTIONAL review of the driver - "Not now" is always available.
  void _maybePromptCompletion() {
    if (_prompting) return;
    final pending = ref.watch(unratedCompletedRidesProvider).valueOrNull ??
        const <RideRequest>[];
    RideRequest? next;
    for (final ride in pending) {
      if (!_promptedRides.contains(ride.rideStatusId)) {
        next = ride;
        break;
      }
    }
    final prompt = next;
    if (prompt == null) return;
    _promptedRides.add(prompt.rideStatusId);
    _prompting = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final rate = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Trip completed!'),
          content: const Text(
            'Your ride is done. How was it? You can rate your driver now '
            'or skip - it is optional.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Not now'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Rate & review'),
            ),
          ],
        ),
      );
      if (!mounted) return;
      _prompting = false;
      if (rate != true) return;
      final status =
          await ref.read(rideRepoProvider).getStatus(prompt.rideStatusId);
      if (status != null && mounted) {
        Navigator.pushNamed(
          context,
          '/rate',
          arguments: (status.id, status.userId),
        );
      }
    });
  }

  @override
  void initState() {
    super.initState();
    _pageController = PageController();
    _tracker = _LiveLocationTracker(ref);
    WidgetsBinding.instance.addObserver(this);
    _startPoll();
    _connectWs();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _tracker.sync(ref.read(activeTrackingRideIdsProvider));
    });
  }

  /// Realtime channel. It carries change notifications only (ids, never
  /// private payloads), so an event is applied by the same quiet re-read as
  /// the poll - instant, and never a loading state. With the socket up the
  /// poll slows to a 30s fallback; with it down the 8s poll takes over.
  void _connectWs() {
    final endpoint = wsEndpointFromApi(apiBaseUrl);
    if (endpoint.isEmpty) return; // demo build: no real socket
    _ws?.dispose();
    _wsConnected = false;
    final client = WsClient(
      endpoint: endpoint,
      tokenProvider: () => ref.read(sessionStoreProvider).readAccessToken(),
      onEvent: (_) => _scheduleWsRefresh(),
      onConnectionChanged: (connected) {
        if (!mounted) return;
        setState(() => _wsConnected = connected);
        _startPoll();
      },
    );
    _ws = client;
    // Public feed changes, plus personal delivery: the server sends ride and
    // chat events to every participant on their `user:<id>` topic, so the
    // app does not need to subscribe per ride.
    client.subscribe('public');
    final me = ref.read(authProvider);
    if (me != null) client.subscribe('user:${me.id}');
    client.connect();
  }

  // The poll is the fallback for the socket: each AsyncNotifier is
  // refreshed through refreshQuietly(), which swaps in the new data only
  // once it has arrived - so a change made on another phone appears here
  // within seconds and no screen ever flashes a skeleton. bumpBadges()
  // still drives the lightweight counts (and the providers that keep the
  // old tick pattern).
  void _scheduleWsRefresh() {
    final now = DateTime.now();
    _wsRefreshFirstAt ??= now;
    if (_wsRefreshDebounce?.isActive ?? false) {
      if (now.difference(_wsRefreshFirstAt!) <
          const Duration(milliseconds: 2000)) {
        _wsRefreshDebounce!.cancel();
      } else {
        return; // already waiting long enough; let it fire
      }
    }
    _wsRefreshDebounce = Timer(
      Duration(milliseconds: 800 + _jitter.nextInt(700)),
      () {
        _wsRefreshFirstAt = null;
        if (mounted) _refreshNow();
      },
    );
  }

  void _refreshNow() {
    if (!mounted) return;
    // Keep driver presence fresh while online, wherever the driver is - the
    // request popup depends on it being current.
    if (ref.exists(myPresenceProvider)) {
      final presence = ref.read(myPresenceProvider).valueOrNull;
      if (presence != null &&
          presence.online &&
          DateTime.now().difference(_lastPresenceBeat) >
              const Duration(minutes: 2)) {
        _lastPresenceBeat = DateTime.now();
        _presenceBeat(presence);
      }
    }
    // Only providers already alive are refreshed: a tab that was never
    // opened must not fetch in the background (it loads when opened).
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
    if (ref.exists(favoritesProvider)) {
      ref.read(favoritesProvider.notifier).refreshQuietly();
    }
    if (ref.exists(myPresenceProvider)) {
      ref.read(myPresenceProvider.notifier).refreshQuietly();
    }
    if (ref.exists(nearbyHailsProvider)) {
      ref.read(nearbyHailsProvider.notifier).refreshQuietly();
    }
    if (ref.exists(myHailProvider)) {
      ref.read(myHailProvider.notifier).refreshQuietly();
    }
    if (ref.exists(emergencyContactsProvider)) {
      ref.read(emergencyContactsProvider.notifier).refreshQuietly();
    }
    bumpBadges(ref);
  }

  /// Presence heartbeat with a fresh GPS fix. Same 2-minute cadence as
  /// before (no new timer); the old code re-sent the coordinates from
  /// when the driver first went online, so a moving driver matched at a
  /// stale spot. Any failure keeps the previous coordinates silently,
  /// and permission is never requested from a heartbeat.
  Future<void> _presenceBeat(DriverPresence presence) async {
    var lat = presence.lat;
    var lng = presence.lng;
    try {
      final permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.whileInUse ||
          permission == LocationPermission.always) {
        final position = await currentPosition(
          timeout: const Duration(seconds: 5),
          accuracy: LocationAccuracy.medium,
        );
        if (position != null &&
            inPakistan(LatLng(position.latitude, position.longitude))) {
          lat = position.latitude;
          lng = position.longitude;
        }
      }
    } catch (_) {
      // Keep the stale coordinates; the next beat retries.
    }
    if (!mounted) return;
    await ref.read(myPresenceProvider.notifier).goOnline(
          lat: lat,
          lng: lng,
          vehicleType: presence.vehicleType,
          seatsAvailable: presence.seatsAvailable,
        );
  }

  void _startPoll() {
    _poll?.cancel();
    // A live socket makes the poll a safety net, not the primary channel.
    final seconds = _wsConnected ? 30 : 8;
    _poll = Timer.periodic(Duration(seconds: seconds), (_) => _refreshNow());
  }

  @override
  void dispose() {
    _poll?.cancel();
    _wsRefreshDebounce?.cancel();
    _ws?.dispose();
    _tracker.dispose();
    _pageController.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // Quiet re-read: the app also resumes after the image picker or any
      // other external activity, and a loading rebuild there would wipe
      // half-filled forms.
      _refreshNow();
      _startPoll();
      _connectWs();
      // Permission may have been granted while the app was away.
      _tracker.resume();
      _tracker.sync(ref.read(activeTrackingRideIdsProvider));
    } else {
      _poll?.cancel();
      _poll = null;
      _wsRefreshDebounce?.cancel();
      _wsRefreshFirstAt = null;
      _ws?.dispose();
      _ws = null;
      _wsConnected = false;
      _tracker.pause();
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(authProvider);
    final isAdmin = me?.isAdmin ?? false;
    // Admins get only admin-relevant screens: the dashboard and their
    // account. Rider tabs (feed, rides, requests, chats) are for users.
    final pages = isAdmin
        ? <Widget>[const AdminScreen(), const ProfileScreen()]
        : <Widget>[
            const FeedScreen(),
            const MyRidesScreen(),
            const RequestsScreen(),
            const ChatListScreen(),
            const ProfileScreen(),
          ];
    final tab = _tab.clamp(0, pages.length - 1);

    // Live location is shared for every active ride where this account is
    // the driver or an accepted companion, not only while the map is open.
    ref.listen(activeTrackingRideIdsProvider, (_, next) {
      _tracker.sync(next);
    });
    // Signing in or out changes the personal socket topic.
    ref.listen(authProvider, (previous, next) {
      if (previous?.id != next?.id) _connectWs();
    });
    _tracker.sync(ref.watch(activeTrackingRideIdsProvider));
    _maybePromptCompletion();
    _maybePromptOffer();
    _maybePromptDecline();
    _maybePromptHail();
    _maybePromptBid();

    final unreadChats =
        isAdmin ? 0 : (ref.watch(unreadChatsProvider).valueOrNull ?? 0);
    final pendingRequests =
        isAdmin ? 0 : (ref.watch(pendingIncomingProvider).valueOrNull ?? 0);
    return Scaffold(
      // PageView gives both navigation taps and left/right swipes; the
      // keep-alive wrapper preserves each tab's scroll and form state.
      body: PageView(
        controller: _pageController,
        onPageChanged: (i) {
          if (i == _tab) return;
          // No refresh here: switching tabs must never hit the server. The
          // pages are kept alive and each Riverpod provider keeps its last
          // value, so a tab shows instantly what it already loaded.
          setState(() => _tab = i);
        },
        children: [
          for (final page in pages) _KeepAlivePage(child: page),
        ],
      ),
      // A real iOS tab bar (Cupertino), not the Material pill-style bar:
      // flat, translucent, icon + label, tinted only when selected.
      bottomNavigationBar: CupertinoTabBar(
        currentIndex: tab,
        activeColor: context.haider.primary,
        inactiveColor: context.haider.inkMuted,
        backgroundColor: context.haider.surface,
        onTap: (i) {
          if (i == _tab) return;
          setState(() => _tab = i);
          _pageController.animateToPage(
            i,
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
          );
        },
        items: isAdmin
            ? const [
                BottomNavigationBarItem(
                  icon: Icon(CupertinoIcons.gear),
                  label: 'Admin',
                ),
                BottomNavigationBarItem(
                  icon: Icon(CupertinoIcons.person_fill),
                  label: 'Profile',
                ),
              ]
            : [
                const BottomNavigationBarItem(
                  icon: Icon(CupertinoIcons.house_fill),
                  label: 'Home',
                ),
                const BottomNavigationBarItem(
                  icon: Icon(CupertinoIcons.car_fill),
                  label: 'My Rides',
                ),
                BottomNavigationBarItem(
                  icon: Badge(
                    isLabelVisible: pendingRequests > 0,
                    label: Text('$pendingRequests'),
                    child: const Icon(CupertinoIcons.person_badge_plus),
                  ),
                  label: 'Requests',
                ),
                BottomNavigationBarItem(
                  icon: Badge(
                    isLabelVisible: unreadChats > 0,
                    label: Text('$unreadChats'),
                    child: const Icon(CupertinoIcons.bubble_left_fill),
                  ),
                  label: 'Chats',
                ),
                const BottomNavigationBarItem(
                  icon: Icon(CupertinoIcons.person_fill),
                  label: 'Profile',
                ),
              ],
      ),
    );
  }
}

/// Keeps each tab alive inside the PageView (same behaviour as the old
/// IndexedStack: scroll position, tabs and half-filled forms survive a swipe).
class _KeepAlivePage extends StatefulWidget {
  const _KeepAlivePage({required this.child});

  final Widget child;

  @override
  State<_KeepAlivePage> createState() => _KeepAlivePageState();
}

class _KeepAlivePageState extends State<_KeepAlivePage>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}

/// Shares this device's position every 15 seconds for each active ride.
/// Both the driver and the accepted companion run it, so each side can see
/// the other on the live map even before opening the map screen.
class _LiveLocationTracker {
  _LiveLocationTracker(this.ref);

  final WidgetRef ref;
  List<String> _ids = const [];
  Timer? _timer;
  bool _pushing = false;
  bool _blocked = false;
  bool _disposed = false;

  void sync(List<String> ids) {
    final same = ids.length == _ids.length && ids.every(_ids.contains);
    _ids = List<String>.of(ids);
    if (_disposed) return;
    if (_ids.isEmpty) {
      _stop();
      return;
    }
    if (!same) {
      // A new ride started: start (or keep) the timer and push immediately.
      _start();
    }
  }

  void pause() => _stop();

  void resume() {
    _blocked = false;
    if (_ids.isNotEmpty) _start();
  }

  void _start() {
    if (_disposed || _blocked || _ids.isEmpty) return;
    _timer ??= Timer.periodic(
      const Duration(seconds: 15),
      (_) => _push(),
    );
    _push();
  }

  void _stop() {
    _timer?.cancel();
    _timer = null;
  }

  Future<void> _push() async {
    if (_disposed || _pushing || _blocked || _ids.isEmpty) return;
    _pushing = true;
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return;
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        _blocked = true;
        _stop();
        return;
      }
      final pos = await currentPosition();
      if (pos == null) return;
      for (final id in List<String>.of(_ids)) {
        if (_disposed) return;
        try {
          await ref.read(extrasRepoProvider).updateTracking(
                rideStatusId: id,
                lat: pos.latitude,
                lng: pos.longitude,
              );
        } catch (_) {
          // Best effort: the next tick retries.
        }
      }
    } catch (_) {
      // Location can fail transiently; the next tick retries.
    } finally {
      _pushing = false;
    }
  }

  void dispose() {
    _disposed = true;
    _stop();
  }
}

/// Home feed (work screen — no living thing, only list motion).
/// Filters: destination, origin city, date window. Sort: soonest first.
class FeedScreen extends ConsumerWidget {
  const FeedScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final feed = ref.watch(feedProvider);
    final filter = ref.watch(feedFilterProvider);
    final me = ref.watch(authProvider);
    final p = context.haider;
    final hour = DateTime.now().hour;
    final greeting = me == null
        ? 'Safar'
        : 'Hello, ${me.name.split(' ').first}';
    final dayPart = hour < 12
        ? 'Good morning'
        : (hour < 17 ? 'Good afternoon' : 'Good evening');
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
        children: [
          // iOS large-title header instead of a Material app bar.
          Padding(
            padding: const EdgeInsets.fromLTRB(
              HaiderSpacing.s16,
              HaiderSpacing.s12,
              HaiderSpacing.s16,
              0,
            ),
            child: Row(
              children: [
                Expanded(
                  // Scale instead of truncating: a long first name must stay
                  // readable next to the driver-mode button.
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      greeting,
                      maxLines: 1,
                      style: HaiderText.title.copyWith(
                        fontSize: 34,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.7,
                        height: 1.1,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: HaiderSpacing.s8),
                const _DriverModeButton(),
                if (!ref.watch(isApiModeProvider)) ...[
                  const SizedBox(width: HaiderSpacing.s8),
                  const HaiderBadge(
                    label: 'Demo mode',
                    kind: HaiderStatusKind.warning,
                    icon: CupertinoIcons.wifi_slash,
                  ),
                ],
              ],
            ),
          ),
          _ProfileGateBanner(),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              HaiderSpacing.s16,
              HaiderSpacing.s8,
              HaiderSpacing.s16,
              0,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$dayPart · find a ride or share your trip',
                  style: HaiderText.small.copyWith(color: p.inkMuted),
                ),
                const SizedBox(height: HaiderSpacing.s12),
                // iOS search field: gray fill, no border, leading glyph.
                InkWell(
                  onTap: () => _showFilters(context, ref),
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: HaiderSpacing.s12,
                      vertical: HaiderSpacing.s12,
                    ),
                    decoration: BoxDecoration(
                      color: p.surfaceHigh,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      children: [
                        Icon(CupertinoIcons.search, color: p.inkMuted),
                        const SizedBox(width: HaiderSpacing.s8),
                        Expanded(
                          child: Text(
                            filter.destinationQuery.isEmpty &&
                                    filter.originQuery.isEmpty
                                ? 'Where are you going?'
                                : '${filter.originQuery.isEmpty ? 'Anywhere' : filter.originQuery} → '
                                    '${filter.destinationQuery.isEmpty ? 'Anywhere' : filter.destinationQuery}',
                            style: HaiderText.body.copyWith(
                              color: filter.destinationQuery.isEmpty &&
                                      filter.originQuery.isEmpty
                                  ? p.inkMuted
                                  : p.ink,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        Icon(CupertinoIcons.slider_horizontal_3, color: p.inkMuted),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: HaiderSpacing.s12),
                // Shareide-style 2x2 service grid: the four things you can
                // do here, each a full-size tap target.
                Row(
                  children: [
                    Expanded(
                      child: _ServiceTile(
                        icon: CupertinoIcons.car_fill,
                        label: 'Ride',
                        subtitle: 'Book a seat',
                        selected: !filter.packageOkOnly &&
                            filter.destinationQuery.isEmpty &&
                            filter.originQuery.isEmpty,
                        onTap: () => ref
                            .read(feedFilterProvider.notifier)
                            .state = const FeedFilter(),
                      ),
                    ),
                    const SizedBox(width: HaiderSpacing.s8),
                    Expanded(
                      child: _ServiceTile(
                        icon: CupertinoIcons.cube_box,
                        label: 'Packages',
                        subtitle: 'Send a parcel',
                        selected: filter.packageOkOnly,
                        onTap: () {
                          final current = ref.read(feedFilterProvider);
                          ref.read(feedFilterProvider.notifier).state =
                              current.copyWith(
                            packageOkOnly: !current.packageOkOnly,
                          );
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: HaiderSpacing.s8),
                Row(
                  children: [
                    Expanded(
                      child: _ServiceTile(
                        icon: CupertinoIcons.building_2_fill,
                        label: 'City to city',
                        subtitle: 'Intercity travel',
                        onTap: () =>
                            Navigator.pushNamed(context, '/ride-now'),
                      ),
                    ),
                    const SizedBox(width: HaiderSpacing.s8),
                    Expanded(
                      child: _ServiceTile(
                        icon: CupertinoIcons.plus_circle,
                        label: 'Post a ride',
                        subtitle: 'Share your trip',
                        onTap: () async {
                          if (await ensureCanPostRide(context, ref)) {
                            if (context.mounted) {
                              Navigator.pushNamed(context, '/post');
                            }
                          }
                        },
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: HaiderSpacing.s12),
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: HaiderSpacing.s16,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Live statuses near you',
                    style: HaiderText.section,
                  ),
                ),
                if (filter.destinationQuery.isNotEmpty ||
                    filter.originQuery.isNotEmpty ||
                    filter.packageOkOnly)
                  Pill.ghost(
                    label: 'Clear filters',
                    onPressed: () {
                      ref.read(feedFilterProvider.notifier).state =
                          const FeedFilter();
                    },
                  ),
              ],
            ),
          ),
          const SizedBox(height: HaiderSpacing.s8),
          Expanded(
            child: feed.when(
              skipLoadingOnReload: true,
              skipLoadingOnRefresh: true,
              loading: () => const _FeedSkeleton(),
              error: (e, _) => HaiderErrorState(
                message: 'Could not load statuses. Try again.',
                onRetry: () => ref.refresh(feedProvider),
              ),
              data: (statuses) {
                if (statuses.isEmpty) {
                  // The feed is cached now (tabs never refetch on their own),
                  // so even the empty state must be pull-to-refreshable.
                  return RefreshIndicator(
                    onRefresh: () async => ref.refresh(feedProvider),
                    child: LayoutBuilder(
                      builder: (context, constraints) => ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        children: [
                          ConstrainedBox(
                            constraints: BoxConstraints(
                              minHeight: constraints.maxHeight,
                            ),
                            child: _EmptyFeed(
                              onPost: () async {
                                if (await ensureCanPostRide(context, ref)) {
                                  if (context.mounted) {
                                    Navigator.pushNamed(context, '/post');
                                  }
                                }
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }
                return RefreshIndicator(
                  onRefresh: () async => ref.refresh(feedProvider),
                  child: ListView.separated(
                    padding: const EdgeInsets.all(HaiderSpacing.s16),
                    itemCount: statuses.length + 1,
                    separatorBuilder: (_, __) =>
                        const SizedBox(height: HaiderSpacing.s12),
                    itemBuilder: (context, i) {
                      // Map first: the live plaza at a glance, then the list.
                      if (i == 0) return _FeedMapStrip(statuses: statuses);
                      final s = statuses[i - 1];
                      return _FeedRow(status: s);
                    },
                  ),
                );
              },
            ),
          ),
          ],
        ),
      ),
      // The empty state has its own post button - never show both stacked.
      bottomNavigationBar: (feed.valueOrNull?.isEmpty ?? false)
          ? null
          : Padding(
              padding: const EdgeInsets.fromLTRB(
                HaiderSpacing.s16,
                HaiderSpacing.s8,
                HaiderSpacing.s16,
                HaiderSpacing.s16,
              ),
              child: _PostStatusButton(),
            ),
    );
  }

  void _showFilters(BuildContext context, WidgetRef ref) {
    final filter = ref.read(feedFilterProvider);
    final dest = TextEditingController(text: filter.destinationQuery);
    final origin = TextEditingController(text: filter.originQuery);
    var packageOkOnly = filter.packageOkOnly;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setSheetState) => Padding(
          padding: EdgeInsets.only(
            left: HaiderSpacing.s16,
            right: HaiderSpacing.s16,
            top: HaiderSpacing.s16,
            bottom:
                MediaQuery.of(context).viewInsets.bottom + HaiderSpacing.s16,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Find a status', style: HaiderText.title),
              const SizedBox(height: HaiderSpacing.s16),
              HaiderTextField(
                label: 'Destination city',
                hint: 'Rawalpindi',
                controller: dest,
              ),
              const SizedBox(height: HaiderSpacing.s16),
              HaiderTextField(
                label: 'Origin city',
                hint: 'Lahore',
                controller: origin,
              ),
              const SizedBox(height: HaiderSpacing.s16),
              const Text('Packages', style: HaiderText.label),
              const SizedBox(height: HaiderSpacing.s8),
              Wrap(
                spacing: HaiderSpacing.s8,
                children: [
                  HaiderChoiceChip(
                    label: 'All rides',
                    selected: !packageOkOnly,
                    onSelected: (_) =>
                        setSheetState(() => packageOkOnly = false),
                  ),
                  HaiderChoiceChip(
                    label: 'Package OK only',
                    selected: packageOkOnly,
                    onSelected: (_) =>
                        setSheetState(() => packageOkOnly = true),
                  ),
                ],
              ),
              const SizedBox(height: HaiderSpacing.s16),
              Pill(
                label: 'Apply filters',
                onPressed: () {
                  ref.read(feedFilterProvider.notifier).state =
                      filter.copyWith(
                    destinationQuery: dest.text.trim(),
                    originQuery: origin.text.trim(),
                    packageOkOnly: packageOkOnly,
                  );
                  Navigator.pop(context);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Post-status button with PROFILE GATING (UI level): the feed is a
/// read-only preview until the profile is complete. A locked tap explains
/// why and routes to Edit Profile — the repository enforces the same rule.
class _PostStatusButton extends ConsumerWidget {
  const _PostStatusButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(authProvider);
    final complete = me?.isProfileComplete ?? false;
    return Pill(
      label: complete ? 'Post a status' : 'Post a status (locked)',
      icon: complete ? CupertinoIcons.plus : CupertinoIcons.lock_fill,
      onPressed: () async {
        if (!complete) {
          HaiderToast.show(
            context,
            'Complete your profile first to post a status.',
            kind: HaiderStatusKind.warning,
          );
          Navigator.pushNamed(context, '/edit-profile');
          return;
        }
        if (await ensureCanPostRide(context, ref) && context.mounted) {
          Navigator.pushNamed(context, '/post');
        }
      },
    );
  }
}

/// Banner shown on the feed while the profile is incomplete: the feed
/// stays readable (preview), but posting/requesting are locked.
class _ProfileGateBanner extends ConsumerWidget {
  const _ProfileGateBanner();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(authProvider);
    if (me == null || me.isProfileComplete) return const SizedBox.shrink();
    final p = context.haider;
    // A progress card beats a plain banner: it says what is missing and how
    // close the account is to unlocking posting and requesting.
    final steps = <bool>[
      me.name.trim().isNotEmpty,
      (me.city ?? '').trim().isNotEmpty,
      me.photoUrl != null,
      (me.bio ?? '').trim().isNotEmpty,
    ];
    final done = steps.where((step) => step).length;
    final progress = done / steps.length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        HaiderSpacing.s16,
        HaiderSpacing.s8,
        HaiderSpacing.s16,
        HaiderSpacing.s8,
      ),
      child: InkWell(
        onTap: () => Navigator.pushNamed(context, '/edit-profile'),
        borderRadius: BorderRadius.circular(HaiderRadius.r12),
        child: Container(
          padding: const EdgeInsets.all(HaiderSpacing.s12),
          decoration: BoxDecoration(
            color: p.primarySoft,
            borderRadius: BorderRadius.circular(HaiderRadius.r12),
            border: Border.all(color: p.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(CupertinoIcons.person_badge_plus, size: 20, color: p.primary),
                  const SizedBox(width: HaiderSpacing.s8),
                  Expanded(
                    child: Text(
                      'Finish your profile',
                      style: HaiderText.body.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Text(
                    '${(progress * 100).round()}%',
                    style: HaiderText.small.copyWith(
                      color: p.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Icon(CupertinoIcons.chevron_right,
                      size: 20, color: p.inkMuted),
                ],
              ),
              const SizedBox(height: HaiderSpacing.s8),
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  value: progress,
                  minHeight: 6,
                  backgroundColor: p.border,
                  color: p.primary,
                ),
              ),
              const SizedBox(height: HaiderSpacing.s4),
              Text(
                'Add a name, city, photo and bio to post or request.',
                style: HaiderText.small.copyWith(color: p.inkMuted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One tile in the home service grid: iOS card with an icon badge, a label
/// and a one-line subtitle. Selected tiles invert (ink background), which
/// reads as "this filter is on" without a separate chip.
class _ServiceTile extends StatelessWidget {
  const _ServiceTile({
    required this.icon,
    required this.label,
    required this.subtitle,
    required this.onTap,
    this.selected = false,
  });

  final IconData icon;
  final String label;
  final String subtitle;
  final VoidCallback onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final p = context.haider;
    final background = selected ? p.ink : p.surface;
    final foreground = selected ? p.background : p.ink;
    final muted = selected ? p.background.withValues(alpha: 0.65) : p.inkMuted;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.all(HaiderSpacing.s12),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: selected ? Colors.transparent : p.border,
            width: 0.5,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: selected
                    ? p.background.withValues(alpha: 0.18)
                    : p.surfaceHigh,
                borderRadius: BorderRadius.circular(11),
              ),
              child: Icon(icon, size: 20, color: foreground),
            ),
            const SizedBox(width: HaiderSpacing.s8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: HaiderText.small.copyWith(
                      color: foreground,
                      fontWeight: FontWeight.w600,
                      fontSize: 13.5,
                    ),
                  ),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: HaiderText.small.copyWith(
                      color: muted,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FeedRow extends ConsumerWidget {
  const _FeedRow({required this.status});

  final RideStatus status;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final posterAsync = ref.watch(_posterProvider(status.userId));
    return posterAsync.when(
      data: (poster) => poster == null
          ? const SizedBox.shrink()
          : StatusCard(
              status: status,
              poster: poster,
              onTap: () => Navigator.pushNamed(
                context,
                '/status',
                arguments: status.id,
              ),
            ),
      loading: () => const HaiderSkeleton.card(),
      error: (_, __) => const SizedBox.shrink(),
    );
  }
}

final _posterProvider = FutureProvider.family<AppUser?, String>((ref, id) async {
  return ref.watch(rideRepoProvider).getUser(id);
});

/// The live plaza on a map, first thing on the feed: every open ride whose
/// pick-up point is known, clamped to Pakistan. Tapping a pin opens the
/// ride, so matching starts from the map rather than from a wall of text.
class _FeedMapStrip extends StatelessWidget {
  const _FeedMapStrip({required this.statuses});

  final List<RideStatus> statuses;

  @override
  Widget build(BuildContext context) {
    final p = context.haider;
    final points = <LatLng>[];
    final markers = <Marker>[];
    for (final status in statuses) {
      final lat = status.originLat;
      final lng = status.originLng;
      if (lat == null || lng == null) continue;
      final point = LatLng(lat, lng);
      if (!inPakistan(point)) continue;
      points.add(point);
      markers.add(
        Marker(
          point: point,
          width: 46,
          height: 46,
          child: GestureDetector(
            onTap: () => Navigator.pushNamed(
              context,
              '/status',
              arguments: status.id,
            ),
            child: Tooltip(
              message: '${status.originText} to ${status.destinationText}',
              child: Icon(
                CupertinoIcons.location_fill,
                size: 40,
                color: p.primary,
                shadows: const [
                  Shadow(color: Colors.black45, blurRadius: 4),
                ],
              ),
            ),
          ),
        ),
      );
    }
    if (points.isEmpty) return const SizedBox.shrink();
    return ClipRRect(
      borderRadius: BorderRadius.circular(HaiderRadius.r16),
      child: SizedBox(
        height: 170,
        child: Stack(
          children: [
            FlutterMap(
              key: ValueKey(
                points.map((p) => '${p.latitude},${p.longitude}').join('|'),
              ),
              options: MapOptions(
                initialCenter: points.first,
                initialZoom: points.length == 1 ? 11 : 6,
                initialCameraFit: points.length > 1
                    ? CameraFit.coordinates(
                        coordinates: points,
                        padding: const EdgeInsets.all(42),
                      )
                    : null,
                cameraConstraint: pakistanCameraConstraint,
                interactionOptions: const InteractionOptions(
                  flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
                ),
              ),
              children: [
                TileLayer(
                  urlTemplate:
                      'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                  userAgentPackageName: 'com.haider.co_ride',
                ),
                MarkerLayer(markers: markers),
              ],
            ),
            Positioned(
              left: HaiderSpacing.s8,
              bottom: HaiderSpacing.s8,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: HaiderSpacing.s8,
                  vertical: HaiderSpacing.s4,
                ),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surface,
                  borderRadius: BorderRadius.circular(HaiderRadius.r12),
                ),
                child: Text(
                  '${markers.length} ride${markers.length == 1 ? '' : 's'} on the map',
                  style: HaiderText.small.copyWith(color: p.inkMuted),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FeedSkeleton extends StatelessWidget {
  const _FeedSkeleton();

  @override
  Widget build(BuildContext context) {
    return ListView.separated(
      padding: const EdgeInsets.all(HaiderSpacing.s16),
      itemCount: 3,
      separatorBuilder: (_, __) => const SizedBox(height: HaiderSpacing.s12),
      itemBuilder: (_, __) => const HaiderSkeleton.card(),
    );
  }
}

class _EmptyFeed extends StatelessWidget {
  const _EmptyFeed({required this.onPost});

  final VoidCallback onPost;

  @override
  Widget build(BuildContext context) {
    // Own empty state (Rule 9): Safar's route-line, not the starter buddy.
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(HaiderSpacing.s24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const RouteLine(state: RouteLineState.waiting, height: 120),
            const SizedBox(height: HaiderSpacing.s24),
            const Text('No live statuses yet',
                textAlign: TextAlign.center, style: HaiderText.title),
            const SizedBox(height: HaiderSpacing.s8),
            Text(
              'Be the first to post a trip — someone heading your way will find you.',
              textAlign: TextAlign.center,
              style: HaiderText.muted
                  .copyWith(color: context.haider.inkMuted),
            ),
            const SizedBox(height: HaiderSpacing.s24),
            Pill(label: 'Post a status', onPressed: onPost),
          ],
        ),
      ),
    );
  }
}

/// Post a status (work screen, form). One job, one primary button.
/// Companion limit 1–6, departure must be in the future.
class PostStatusScreen extends ConsumerStatefulWidget {
  const PostStatusScreen({super.key, this.existing});

  final RideStatus? existing;

  @override
  ConsumerState<PostStatusScreen> createState() => _PostStatusScreenState();
}

class _PostStatusScreenState extends ConsumerState<PostStatusScreen> {
  late final TextEditingController _origin;
  late final TextEditingController _destination;
  late final TextEditingController _notes;
  late final TextEditingController _vehicle;
  late final TextEditingController _distance;
  late final TextEditingController _askedFare;
  DateTime _departure = DateTime.now().add(const Duration(days: 1, hours: 3));
  TripType _tripType = TripType.oneWay;
  DateTime? _returnTime;
  int _limit = 2;
  GenderPreference _gender = GenderPreference.any;
  bool _hasVehicle = false;
  bool _acceptsPackage = false;
  late final TextEditingController _pkgTerms;
  String? _error;
  bool _saving = false;

  /// Picked points for the map preview: current GPS spot for "From" and the
  /// searched destination for "To". They are posted with the status.
  GeoPlace? _fromPlace;
  GeoPlace? _toPlace;
  bool _locating = false;

  /// Live fare estimate for the current distance, so the driver sees the
  /// suggested price before posting instead of guessing.
  FareEstimate? _estimate;
  bool _estimating = false;
  Timer? _estimateTimer;
  bool _moreOptions = false;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _origin = TextEditingController(text: e?.originText ?? '');
    _destination = TextEditingController(text: e?.destinationText ?? '');
    _notes = TextEditingController(text: e?.notes ?? '');
    _vehicle = TextEditingController(text: e?.vehicleDetails ?? '');
    _distance = TextEditingController(
      text: e?.distanceKm == null ? '' : e!.distanceKm!.toStringAsFixed(0),
    );
    _askedFare = TextEditingController(
      text: e?.askedFare == null ? '' : e!.askedFare!.toStringAsFixed(0),
    );
    if (e != null) {
      _departure = e.departureTime;
      _tripType = e.tripType;
      _returnTime = e.returnTime;
      _limit = e.companionLimit;
      _gender = e.genderPreference;
      _hasVehicle = e.hasVehicle;
      _acceptsPackage = e.acceptsPackage;
      if (e.originLat != null && e.originLng != null) {
        _fromPlace = GeoPlace(
          name: e.originText,
          lat: e.originLat!,
          lon: e.originLng!,
        );
      }
      if (e.destinationLat != null && e.destinationLng != null) {
        _toPlace = GeoPlace(
          name: e.destinationText,
          lat: e.destinationLat!,
          lon: e.destinationLng!,
        );
      }
    }
    _pkgTerms = TextEditingController(text: e?.packageTerms ?? '');
    _moreOptions = e != null &&
        (e.acceptsPackage ||
            e.notes.trim().isNotEmpty ||
            e.companionLimit != 2 ||
            e.genderPreference != GenderPreference.any);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _refreshDistance();
        _queueEstimate();
      }
    });
    final me = ref.read(authProvider);
    final driverVerified = me?.isDriverVerified == true ||
        me?.driverStatus == DriverStatus.approved;
    if (driverVerified) {
      _hasVehicle = true;
      if (_vehicle.text.trim().isEmpty &&
          (me?.vehicleModel ?? '').trim().isNotEmpty) {
        _vehicle.text = me!.vehicleModel!.trim();
      }
    }
  }

  /// True when this account is an admin-approved driver: the vehicle is
  /// implied, so the "I have a vehicle" switch is hidden.
  bool get _driverVerified {
    final me = ref.read(authProvider);
    final profile = ref.read(driverProfileProvider).valueOrNull;
    return me?.isDriverVerified == true ||
        me?.driverStatus == DriverStatus.approved ||
        profile?.isDriverVerified == true ||
        profile?.driverStatus == DriverStatus.approved;
  }

  @override
  void dispose() {
    _origin.dispose();
    _destination.dispose();
    _notes.dispose();
    _vehicle.dispose();
    _distance.dispose();
    _askedFare.dispose();
    _pkgTerms.dispose();
    _estimateTimer?.cancel();
    super.dispose();
  }

  Future<void> _pickDateTime() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _departure,
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 30)),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_departure),
    );
    if (time == null) return;
    setState(() {
      _departure = DateTime(
        date.year, date.month, date.day, time.hour, time.minute,
      );
    });
  }

  /// Return leg: never before departure, at most 30 days out.
  Future<void> _pickReturnTime() async {
    final base = _returnTime ?? _departure.add(const Duration(hours: 6));
    final date = await showDatePicker(
      context: context,
      initialDate: base,
      firstDate: _departure,
      lastDate: DateTime.now().add(const Duration(days: 30)),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(base),
    );
    if (time == null) return;
    var picked = DateTime(
      date.year, date.month, date.day, time.hour, time.minute,
    );
    if (!picked.isAfter(_departure)) {
      picked = _departure.add(const Duration(hours: 1));
    }
    setState(() => _returnTime = picked);
  }

  /// Capture the current GPS position for "From" and name it via OSM.
  Future<void> _useCurrentLocation() async {
    if (_locating) return;
    setState(() => _locating = true);
    try {
      final pos = await currentPosition();
      if (pos == null) {
        throw StateError(
          'Could not get your position. Turn on GPS, or pick the point on the map.',
        );
      }
      GeoPlace? named;
      try {
        named = await ref.read(extrasRepoProvider).reverseGeocode(
              lat: pos.latitude,
              lon: pos.longitude,
            );
      } catch (_) {
        // Naming is best effort; the coordinates still work.
      }
      final place = named ??
          GeoPlace(
            name: 'Current location',
            lat: pos.latitude,
            lon: pos.longitude,
          );
      if (!mounted) return;
      setState(() {
        _fromPlace = place;
        _origin.text = place.name;
      });
      await _refreshDistance();
    } catch (e) {
      if (mounted) {
        HaiderToast.show(
          context,
          e.toString().replaceFirst('StateError: ', ''),
          kind: HaiderStatusKind.danger,
        );
      }
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  /// Resolve typed text to a point (used when a field is submitted).
  Future<GeoPlace?> _firstPlace(String query) async {
    if (query.trim().length < 2) return null;
    try {
      final found =
          await ref.read(extrasRepoProvider).searchPlaces(query.trim());
      return found.isEmpty ? null : found.first;
    } catch (_) {
      return null;
    }
  }

  Future<void> _resolveOriginText() async {
    final place = await _firstPlace(_origin.text);
    if (place != null && mounted) {
      setState(() => _fromPlace = place);
      await _refreshDistance();
    }
  }

  Future<void> _resolveDestinationText() async {
    final place = await _firstPlace(_destination.text);
    if (place != null && mounted) {
      setState(() => _toPlace = place);
      await _refreshDistance();
    }
  }

  /// Once both ends are known, fill the distance from the real road route
  /// (the field stays editable). Without this the status went out with
  /// "— km" and only the minimum fare could be estimated.
  Future<void> _refreshDistance() async {
    final from = _fromPlace;
    final to = _toPlace;
    if (from == null || to == null) return;
    final km = await roadDistanceKm(
      LatLng(from.lat, from.lon),
      LatLng(to.lat, to.lon),
    );
    if (km == null || !mounted) return;
    setState(() => _distance.text = km.toStringAsFixed(1));
    _queueEstimate();
  }

  /// Ask the server's live pricing rules for a suggested fare once the
  /// distance settles. Debounced: typing "3", "38", "380" is one call.
  void _queueEstimate() {
    _estimateTimer?.cancel();
    _estimateTimer = Timer(const Duration(milliseconds: 450), _loadEstimate);
  }

  Future<void> _loadEstimate() async {
    final km = double.tryParse(_distance.text.trim());
    if (km == null || km <= 0) {
      if (mounted && _estimate != null) setState(() => _estimate = null);
      return;
    }
    setState(() => _estimating = true);
    try {
      final estimate =
          await ref.read(extrasRepoProvider).estimateFare(distanceKm: km);
      if (mounted) setState(() => _estimate = estimate);
    } catch (_) {
      // Pricing is optional here: the driver can still type a fare.
    } finally {
      if (mounted) setState(() => _estimating = false);
    }
  }

  /// Open the full-screen OSM picker and return the chosen point.
  Future<GeoPlace?> _pickOnMap({
    required String title,
    GeoPlace? initial,
  }) {
    final from = _fromPlace;
    return Navigator.of(context).push<GeoPlace>(
      MaterialPageRoute(
        builder: (_) => PlacePickerScreen(
          title: title,
          initial: initial,
          fallbackCenter: from == null ? null : LatLng(from.lat, from.lon),
        ),
      ),
    );
  }

  Future<void> _pickDestination({LatLng? at}) async {
    final place = await _pickOnMap(
      title: 'Pick destination',
      initial: at != null
          ? GeoPlace(name: '', lat: at.latitude, lon: at.longitude)
          : _toPlace,
    );
    if (place == null || !mounted) return;
    setState(() {
      _toPlace = place;
      _destination.text = place.name;
    });
    await _refreshDistance();
  }

  Future<void> _pickOrigin({LatLng? at}) async {
    final place = await _pickOnMap(
      title: 'Pick pickup point',
      initial: at != null
          ? GeoPlace(name: '', lat: at.latitude, lon: at.longitude)
          : _fromPlace,
    );
    if (place == null || !mounted) return;
    setState(() {
      _fromPlace = place;
      _origin.text = place.name;
    });
    await _refreshDistance();
  }

  /// OpenStreetMap preview of the picked points, with a search button.
  Widget _mapPreview() {
    final from = _fromPlace;
    final to = _toPlace;
    final points = <LatLng>[
      if (from != null) LatLng(from.lat, from.lon),
      if (to != null) LatLng(to.lat, to.lon),
    ];
    return ClipRRect(
      borderRadius: BorderRadius.circular(HaiderRadius.r16),
      child: SizedBox(
        height: 220,
        child: Stack(
          children: [
            FlutterMap(
              key: ValueKey(
                points.map((p) => '${p.latitude},${p.longitude}').join('|'),
              ),
              options: MapOptions(
                initialCenter: points.isEmpty || !inPakistan(points.first)
                    ? pakistanCenter
                    : points.first,
                initialZoom: points.isEmpty ? 5 : 13,
                initialCameraFit: points.length > 1
                    ? CameraFit.coordinates(
                        coordinates: points,
                        padding: const EdgeInsets.all(48),
                      )
                    : null,
                cameraConstraint: pakistanCameraConstraint,
                interactionOptions: const InteractionOptions(
                  flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
                ),
                onTap: (_, point) => _pickDestination(at: point),
              ),
              children: [
                TileLayer(
                  urlTemplate:
                      'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                  userAgentPackageName: 'com.haider.co_ride',
                ),
                MarkerLayer(
                  markers: [
                    if (from != null)
                      Marker(
                        point: LatLng(from.lat, from.lon),
                        width: 40,
                        height: 40,
                        child: const Icon(
                          CupertinoIcons.circle_fill,
                          color: Colors.green,
                          size: 32,
                        ),
                      ),
                    if (to != null)
                      Marker(
                        point: LatLng(to.lat, to.lon),
                        width: 40,
                        height: 40,
                        child: const Icon(
                          CupertinoIcons.location_fill,
                          color: Colors.red,
                          size: 36,
                        ),
                      ),
                  ],
                ),
              ],
            ),
            Positioned(
              top: HaiderSpacing.s8,
              right: HaiderSpacing.s8,
              child: Material(
                color: Theme.of(context).colorScheme.surface,
                elevation: 3,
                shape: const CircleBorder(),
                child: IconButton(
                  icon: const Icon(CupertinoIcons.search),
                  tooltip: 'Pick on map',
                  onPressed: _pickDestination,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _save() async {
    final me = ref.read(authProvider);
    if (me == null) {
      setState(() => _error = 'Log in first to post a status.');
      return;
    }
    setState(() {
      _error = null;
      _saving = true;
    });
    try {
      final repo = ref.read(rideRepoProvider);
      final distance = double.tryParse(_distance.text.trim());
      final asked = double.tryParse(_askedFare.text.trim());
      final verifiedDriver = _driverVerified;
      final hasVehicle = _hasVehicle || verifiedDriver;
      final vehicleText = _vehicle.text.trim().isEmpty
          ? (me.vehicleModel ?? '').trim()
          : _vehicle.text.trim();
      if (widget.existing == null) {
        await repo.postStatus(
          RideStatus(
            id: '',
            userId: me.id,
            originText: _origin.text,
            originLat: _fromPlace?.lat,
            originLng: _fromPlace?.lon,
            destinationText: _destination.text,
            destinationLat: _toPlace?.lat,
            destinationLng: _toPlace?.lon,
            departureTime: _departure,
            tripType: _tripType,
            returnTime: _tripType == TripType.twoWay ? _returnTime : null,
            notes: _notes.text,
            companionLimit: _limit,
            genderPreference: _gender,
            hasVehicle: hasVehicle,
            vehicleDetails: hasVehicle ? vehicleText : null,
            // Fare sharing is always on: cost is shared with companions.
            fareSplit: true,
            acceptsPackage: _acceptsPackage,
            packageTerms: _acceptsPackage ? _pkgTerms.text : '',
            distanceKm: distance,
            askedFare: asked,
            createdAt: DateTime.now(),
          ),
        );
      } else {
        await repo.updateStatus(
          widget.existing!.copyWith(
            // Switching back to one-way drops an old return time.
            clearReturnTime: _tripType != TripType.twoWay,
            originText: _origin.text,
            originLat: _fromPlace?.lat,
            originLng: _fromPlace?.lon,
            destinationText: _destination.text,
            destinationLat: _toPlace?.lat,
            destinationLng: _toPlace?.lon,
            departureTime: _departure,
            tripType: _tripType,
            returnTime: _tripType == TripType.twoWay ? _returnTime : null,
            notes: _notes.text,
            companionLimit: _limit,
            genderPreference: _gender,
            hasVehicle: hasVehicle,
            vehicleDetails: hasVehicle ? vehicleText : null,
            fareSplit: true,
            acceptsPackage: _acceptsPackage,
            packageTerms: _acceptsPackage ? _pkgTerms.text : '',
            distanceKm: distance,
            askedFare: asked,
          ),
        );
      }
      ref.invalidate(feedProvider);
      bumpRefresh(ref);
      if (!mounted) return;
      Navigator.pop(context);
      HaiderToast.show(context, 'Status posted', kind: HaiderStatusKind.success);
    } catch (e) {
      setState(() => _error = e.toString().replaceFirst('StateError: ', ''));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.haider;
    final isEdit = widget.existing != null;
    final me = ref.watch(authProvider);
    final driverProfile = ref.watch(driverProfileProvider).valueOrNull;
    final verifiedDriver = me?.isDriverVerified == true ||
        me?.driverStatus == DriverStatus.approved ||
        driverProfile?.isDriverVerified == true ||
        driverProfile?.driverStatus == DriverStatus.approved;
    return Scaffold(
      appBar: AppBar(title: Text(isEdit ? 'Edit status' : 'Post a status')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(HaiderSpacing.s16),
          children: [
            HaiderTextField(
              label: 'From (area or landmark)',
              hint: 'DHA Phase 5, Lahore',
              controller: _origin,
              helper: 'General area only — never your exact home address.',
              onChanged: (value) {
                if (_fromPlace != null && value != _fromPlace!.name) {
                  setState(() => _fromPlace = null);
                }
              },
              onSubmitted: (_) => _resolveOriginText(),
            ),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: HaiderSpacing.s8,
              children: [
                TextButton.icon(
                  onPressed: _locating ? null : _useCurrentLocation,
                  icon: _locating
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(CupertinoIcons.location_fill),
                  label: Text(
                    _locating ? 'Locating…' : 'Use my current location',
                  ),
                ),
                TextButton.icon(
                  onPressed: () => _pickOrigin(),
                  icon: const Icon(CupertinoIcons.map),
                  label: const Text('Pick on map'),
                ),
              ],
            ),
            const SizedBox(height: HaiderSpacing.s8),
            HaiderTextField(
              label: 'To (destination city)',
              hint: 'Search or type a destination',
              controller: _destination,
              onChanged: (value) {
                if (_toPlace != null && value != _toPlace!.name) {
                  setState(() => _toPlace = null);
                }
              },
              onSubmitted: (_) => _resolveDestinationText(),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: () => _pickDestination(),
                icon: const Icon(CupertinoIcons.map_pin),
                label: const Text('Pick destination on map'),
              ),
            ),
            const SizedBox(height: HaiderSpacing.s8),
            _mapPreview(),
            const SizedBox(height: HaiderSpacing.s4),
            Text(
              'Tap the map or the search button to pick the exact destination.',
              style: HaiderText.small.copyWith(color: p.inkMuted),
            ),
            const SizedBox(height: HaiderSpacing.s16),
            // When: the second thing a companion looks for.
            Text('Departure', style: HaiderText.label.copyWith(color: p.ink)),
            const SizedBox(height: HaiderSpacing.s8),
            Pill.secondary(
              label: formatDeparture(_departure),
              icon: CupertinoIcons.calendar,
              onPressed: _pickDateTime,
            ),
            const SizedBox(height: HaiderSpacing.s16),
            // One-way or round trip: a return leg changes what companions plan for.
            Text('Trip', style: HaiderText.label.copyWith(color: p.ink)),
            const SizedBox(height: HaiderSpacing.s8),
            CupertinoSlidingSegmentedControl<TripType>(
              groupValue: _tripType,
              backgroundColor: p.surfaceHigh,
              thumbColor: p.surface,
              children: {
                for (final t in TripType.values)
                  t: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      t.label,
                      style: HaiderText.small.copyWith(
                        color: p.ink,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
              },
              onValueChanged: (t) {
                if (t == null) return;
                setState(() {
                  _tripType = t;
                  if (t == TripType.twoWay) {
                    _returnTime ??= _departure.add(const Duration(hours: 6));
                  }
                });
              },
            ),
            if (_tripType == TripType.twoWay) ...[
              const SizedBox(height: HaiderSpacing.s8),
              Pill.secondary(
                label: _returnTime == null
                    ? 'Pick return time'
                    : 'Return: ${formatDeparture(_returnTime!)}',
                icon: CupertinoIcons.arrow_uturn_left,
                onPressed: _pickReturnTime,
              ),
            ],
            const SizedBox(height: HaiderSpacing.s16),
            // Distance drives the fare below. It is filled from the real
            // road route once both ends are picked, but stays editable.
            HaiderTextField(
              label: 'Distance (km)',
              hint: '380',
              controller: _distance,
              keyboardType: TextInputType.number,
              onChanged: (_) => _queueEstimate(),
              helper: 'Used to estimate the fare from the live pricing rules.',
            ),
            if (_estimating || _estimate != null) ...[
              const SizedBox(height: HaiderSpacing.s8),
              _FareEstimateCard(
                estimate: _estimate,
                loading: _estimating,
                onUse: _estimate == null
                    ? null
                    : () => setState(() {
                          _askedFare.text =
                              _estimate!.estimatedFare.toStringAsFixed(0);
                        }),
              ),
            ],
            const SizedBox(height: HaiderSpacing.s16),
            // The price: the third essential field, one tap from posting.
            HaiderTextField(
              label: 'Your fare (Rs, optional)',
              hint: 'Leave empty to use the estimate',
              controller: _askedFare,
              keyboardType: TextInputType.number,
              helper: 'Set your own asking fare. Companions can offer a fare when they request.',
            ),
            const SizedBox(height: HaiderSpacing.s16),
            // Everything else is optional and collapsed, so posting is
            // From → To → Time → Fare instead of a wall of switches.
            Container(
              decoration: BoxDecoration(
                border: Border.all(color: Theme.of(context).dividerColor),
                borderRadius: BorderRadius.circular(HaiderRadius.r16),
              ),
              child: ExpansionTile(
                initiallyExpanded: _moreOptions,
                onExpansionChanged: (value) => _moreOptions = value,
                shape: const Border(),
                collapsedShape: const Border(),
                title: Text(
                  'More options',
                  style: HaiderText.body.copyWith(fontWeight: FontWeight.w600),
                ),
                subtitle: Text(
                  'Packages, seats, who can join, vehicle, notes',
                  style: HaiderText.small.copyWith(color: p.inkMuted),
                ),
                childrenPadding: const EdgeInsets.fromLTRB(
                  HaiderSpacing.s16,
                  0,
                  HaiderSpacing.s16,
                  HaiderSpacing.s16,
                ),
                children: [
                  SwitchListTile(
                    title: Text(
                      'Also willing to carry a package?',
                      style: HaiderText.body,
                    ),
                    subtitle: Text(
                      'Someone can ask you to take a parcel on this trip. You decide per request.',
                      style: HaiderText.small.copyWith(color: p.inkMuted),
                    ),
                    value: _acceptsPackage,
                    onChanged: (v) => setState(() => _acceptsPackage = v),
                    contentPadding: EdgeInsets.zero,
                  ),
                  if (_acceptsPackage)
                    HaiderTextField(
                      label: 'Package terms (short note)',
                      hint: 'Boot space for one parcel up to 15 kg. No fragile items.',
                      controller: _pkgTerms,
                      maxLines: 2,
                      helper: 'Say what you will and will not carry. No cash, no valuables, nothing illegal — ever.',
                    ),
                  const SizedBox(height: HaiderSpacing.s16),
                  Text(
                    'Companions',
                    style: HaiderText.label.copyWith(color: p.ink),
                  ),
                  const SizedBox(height: HaiderSpacing.s8),
                  Wrap(
                    spacing: HaiderSpacing.s8,
                    children: List.generate(6, (i) {
                      final n = i + 1;
                      return HaiderChoiceChip(
                        label: '$n',
                        selected: _limit == n,
                        onSelected: (_) => setState(() => _limit = n),
                      );
                    }),
                  ),
                  const SizedBox(height: HaiderSpacing.s16),
                  Text(
                    'Who can join',
                    style: HaiderText.label.copyWith(color: p.ink),
                  ),
                  const SizedBox(height: HaiderSpacing.s8),
                  Wrap(
                    spacing: HaiderSpacing.s8,
                    children: GenderPreference.values.map((g) {
                      return HaiderChoiceChip(
                        label: g.label,
                        selected: _gender == g,
                        onSelected: (_) => setState(() => _gender = g),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: HaiderSpacing.s16),
                  if (verifiedDriver)
                    // Verified drivers already have a checked vehicle: only
                    // the field is shown, so they can change it for today.
                    HaiderTextField(
                      label: 'Vehicle',
                      hint: 'Honda City',
                      controller: _vehicle,
                      helper: 'Change it only if you are using a different vehicle today.',
                    )
                  else ...[
                    SwitchListTile(
                      title: Text('I have a vehicle', style: HaiderText.body),
                      value: _hasVehicle,
                      onChanged: (v) => setState(() => _hasVehicle = v),
                      contentPadding: EdgeInsets.zero,
                    ),
                    if (_hasVehicle)
                      HaiderTextField(
                        label: 'Vehicle',
                        hint: 'Honda City',
                        controller: _vehicle,
                      ),
                  ],
                  const SizedBox(height: HaiderSpacing.s16),
                  HaiderTextField(
                    label: 'Notes (optional)',
                    hint: 'Anything companions should know',
                    controller: _notes,
                    maxLines: 3,
                  ),
                ],
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: HaiderSpacing.s16),
              Row(
                children: [
                  Icon(CupertinoIcons.exclamationmark_circle,
                      size: 16,
                      color: HaiderStatus.of(HaiderStatusKind.danger, p)),
                  const SizedBox(width: HaiderSpacing.s8),
                  Expanded(
                    child: Text(
                      _error!,
                      style: HaiderText.small.copyWith(
                        color: HaiderStatus.of(HaiderStatusKind.danger, p),
                      ),
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: HaiderSpacing.s24),
            Pill(
              label: isEdit ? 'Save changes' : 'Post status',
              loading: _saving,
              onPressed: _saving ? null : _save,
            ),
            const SizedBox(height: HaiderSpacing.s8),
            Text(
              'Your exact pickup point stays private until you accept a request.',
              style: HaiderText.small.copyWith(color: p.inkMuted),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

/// Suggested fare from the server's live pricing rules, with a one-tap
/// "Use" so a driver never has to guess.
class _FareEstimateCard extends StatelessWidget {
  const _FareEstimateCard({
    required this.estimate,
    required this.loading,
    required this.onUse,
  });

  final FareEstimate? estimate;
  final bool loading;
  final VoidCallback? onUse;

  @override
  Widget build(BuildContext context) {
    final p = context.haider;
    final value = estimate;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(HaiderSpacing.s12),
        child: Row(
          children: [
            Icon(CupertinoIcons.tag, color: p.primary),
            const SizedBox(width: HaiderSpacing.s12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    loading && value == null
                        ? 'Estimating fare…'
                        : 'Suggested fare',
                    style: HaiderText.small.copyWith(color: p.inkMuted),
                  ),
                  if (value != null)
                    Text(
                      'Rs ${value.estimatedFare.toStringAsFixed(0)}',
                      style: HaiderText.section.copyWith(
                        fontWeight: FontWeight.w700,
                        color: p.primary,
                      ),
                    ),
                  if (value != null)
                    Text(
                      'Minimum Rs ${value.minimumFare.toStringAsFixed(0)}'
                      '${value.hasSurge ? ' · surge x${value.surgeMultiplier.toStringAsFixed(1)}' : ''}',
                      style: HaiderText.small.copyWith(color: p.inkMuted),
                    ),
                ],
              ),
            ),
            if (onUse != null)
              TextButton(onPressed: onUse, child: const Text('Use')),
          ],
        ),
      ),
    );
  }
}

/// Driver mode right from the home header: a small capsule with a blinking
/// green light while online. Only verified drivers see it.
class _DriverModeButton extends ConsumerStatefulWidget {
  const _DriverModeButton();

  @override
  ConsumerState<_DriverModeButton> createState() => _DriverModeButtonState();
}

class _DriverModeButtonState extends ConsumerState<_DriverModeButton> {
  bool _busy = false;

  Future<void> _toggle(bool online) async {
    if (_busy) return;
    if (online) {
      await ref.read(myPresenceProvider.notifier).goOffline();
      return;
    }
    final confirmed = await confirmGoLive(context);
    if (!confirmed || !mounted) return;
    setState(() => _busy = true);
    try {
      final pos = await currentPosition();
      if (!mounted) return;
      if (pos == null) {
        HaiderToast.show(
          context,
          'Location is off. Turn on GPS and allow location to go online.',
          kind: HaiderStatusKind.warning,
        );
        return;
      }
      final me = ref.read(authProvider);
      await ref.read(myPresenceProvider.notifier).goOnline(
            lat: pos.latitude,
            lng: pos.longitude,
            vehicleType: me?.vehicleType ?? 'car',
            seatsAvailable: 3,
          );
    } catch (e) {
      if (mounted) {
        HaiderToast.show(
          context,
          e.toString().replaceFirst('ApiException: ', ''),
          kind: HaiderStatusKind.danger,
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(authProvider);
    if (!driverCanPost(me)) return const SizedBox.shrink();
    final p = context.haider;
    final online = ref.watch(myPresenceProvider).valueOrNull?.online ?? false;
    final success = HaiderStatus.of(HaiderStatusKind.success, p);
    return InkWell(
      onTap: _busy ? null : () => _toggle(online),
      borderRadius: BorderRadius.circular(999),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: online ? success.withValues(alpha: 0.10) : p.surfaceHigh,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: online ? success.withValues(alpha: 0.35) : p.border,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_busy)
              SizedBox(
                width: 12,
                height: 12,
                child: CircularProgressIndicator(
                  strokeWidth: 1.5,
                  color: p.inkMuted,
                ),
              )
            else if (online)
              const LiveDot()
            else
              Icon(CupertinoIcons.power, size: 14, color: p.inkMuted),
            const SizedBox(width: 6),
            Text(
              _busy ? 'Locating…' : (online ? 'Online' : 'Go online'),
              style: HaiderText.small.copyWith(
                color: online ? success : p.ink,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
