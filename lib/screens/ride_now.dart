import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart'
    show CupertinoIcons, CupertinoSlidingSegmentedControl, CupertinoSwitch;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:haider_ui/haider_ui.dart';
import 'package:latlong2/latlong.dart';

import '../core/location.dart';
import '../models/models.dart';
import '../providers.dart';
import '../widgets/common.dart';
import '../widgets/driver_gate.dart';
import '../widgets/fare_dialog.dart';
import '../widgets/live_dot.dart';
import '../widgets/money_stepper.dart';
import '../widgets/pill.dart';
import 'place_picker.dart';

String _rs(double? value) =>
    value == null ? 'No fare' : 'Rs ${value.toStringAsFixed(0)}';

String _friendly(Object error) {
  final text = error.toString();
  for (final prefix in const [
    'StateError: ',
    'ApiException: ',
    'Exception: ',
  ]) {
    if (text.startsWith(prefix)) return text.substring(prefix.length);
  }
  return text;
}

enum _Mode { rider, driver }

/// Ride now: the inDrive-style flow. A rider asks for a ride, nearby drivers
/// in driver mode see it and bid; the rider accepts one bid and the pair
/// continues in the normal ride (chat, live map, SOS, payment).
class RideNowScreen extends ConsumerStatefulWidget {
  const RideNowScreen({super.key});

  @override
  ConsumerState<RideNowScreen> createState() => _RideNowScreenState();
}

class _RideNowScreenState extends ConsumerState<RideNowScreen> {
  final _origin = TextEditingController();
  final _destination = TextEditingController();
  final _fare = TextEditingController();

  _Mode _mode = _Mode.rider;
  int _seats = 1;
  TripType _tripType = TripType.oneWay;

  // Fare band for the picked route (distance-based, from the server rules).
  double? _distanceKm;
  double? _fareMin;
  double? _fareMax;
  double? _fareEstimate;
  bool _estimatingFare = false;

  // Popups are shown once per request/bid and never stacked.

  int _driverSeats = 3;
  GeoPlace? _originPlace;
  GeoPlace? _destinationPlace;

  String get _vehicleType => ref.read(authProvider)?.vehicleType ?? 'car';

  HailRequest? _myHail;
  List<DriverPresence> _nearbyDrivers = const [];
  List<HailRequest> _nearbyHails = const [];
  double? _lat;
  double? _lng;
  bool _loading = true;
  bool _busy = false;
  String? _error;
  String? _matchedDriver;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _locate();
    _timer = Timer.periodic(const Duration(seconds: 6), (_) => _refresh());
  }

  @override
  void dispose() {
    _timer?.cancel();
    _origin.dispose();
    _destination.dispose();
    _fare.dispose();
    super.dispose();
  }

  Future<void> _locate() async {
    try {
      final pos = await currentPosition();
      if (!mounted) return;
      setState(() {
        _lat = pos?.latitude;
        _lng = pos?.longitude;
      });
    } catch (_) {
      // Without GPS the text fields still work; the nearby lists stay empty.
    }
    await _refresh();
  }

  Future<void> _refresh() async {
    if (_busy) return;
    final repo = ref.read(hailRepoProvider);
    try {
      final hail = await repo.myHail();
      DriverPresence? presence;
      try {
        presence = await ref.read(myPresenceProvider.future);
      } catch (_) {
        presence = null;
      }
      final online = presence?.online ?? false;
      var drivers = <DriverPresence>[];
      var hails = <HailRequest>[];
      if (_mode == _Mode.driver && online && _lat != null && _lng != null) {
        // Presence is a heartbeat: it keeps the driver "nearby" and fresh.
        await ref.read(myPresenceProvider.notifier).goOnline(
              lat: _lat!,
              lng: _lng!,
              vehicleType: _vehicleType,
              seatsAvailable: _driverSeats,
            );
        hails = await repo.nearbyHails();
      } else if (_mode == _Mode.rider && _lat != null && _lng != null) {
        drivers = await repo.nearbyDrivers(lat: _lat!, lng: _lng!);
      }
      if (!mounted) return;
      setState(() {
        _myHail = hail;
        _nearbyDrivers = drivers;
        _nearbyHails = hails;
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = _friendly(e);
        _loading = false;
      });
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } catch (e) {
      if (mounted) {
        HaiderToast.show(
          context,
          _friendly(e),
          kind: HaiderStatusKind.danger,
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
      await _refresh();
    }
  }

  Future<void> _pickPlace({required bool origin}) async {
    final place = await Navigator.push<GeoPlace>(
      context,
      MaterialPageRoute(
        builder: (_) => PlacePickerScreen(
          title: origin ? 'Pick pickup point' : 'Pick destination',
          initial: origin ? _originPlace : _destinationPlace,
          fallbackCenter:
              _lat != null && _lng != null ? LatLng(_lat!, _lng!) : null,
        ),
      ),
    );
    if (place == null || !mounted) return;
    setState(() {
      if (origin) {
        _originPlace = place;
        _origin.text = place.name;
      } else {
        _destinationPlace = place;
        _destination.text = place.name;
      }
    });
    await _refreshDistance();
  }

  double _haversineKm(double lat1, double lon1, double lat2, double lon2) {
    const earth = 6371.0;
    final dLat = (lat2 - lat1) * math.pi / 180;
    final dLon = (lon2 - lon1) * math.pi / 180;
    final a = math.pow(math.sin(dLat / 2), 2) +
        math.cos(lat1 * math.pi / 180) *
            math.cos(lat2 * math.pi / 180) *
            math.pow(math.sin(dLon / 2), 2);
    return earth * 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
  }

  /// When both ends are picked: show the distance and the fare band, and
  /// prefill the offer with the estimate (still editable). The band comes
  /// from the server, the same numbers it validates against.
  Future<void> _refreshDistance() async {
    final from = _originPlace;
    final to = _destinationPlace;
    if (from == null || to == null) return;
    setState(() => _estimatingFare = true);
    try {
      final estimate = await ref.read(hailRepoProvider).estimateHail(
            originLat: from.lat,
            originLng: from.lon,
            destinationLat: to.lat,
            destinationLng: to.lon,
          );
      if (!mounted) return;
      _applyEstimate(
        distanceKm: estimate.distanceKm,
        fareMin: estimate.fareMin,
        fareMax: estimate.fareMax,
        fareEstimate: estimate.fareEstimate,
      );
    } catch (_) {
      // Offline fallback: straight-line distance and the same pricing rules.
      try {
        final km = _haversineKm(from.lat, from.lon, to.lat, to.lon);
        final estimate =
            await ref.read(extrasRepoProvider).estimateFare(distanceKm: km);
        if (!mounted) return;
        final floor = estimate.minimumFare > estimate.estimatedFare * 0.7
            ? estimate.minimumFare
            : estimate.estimatedFare * 0.7;
        _applyEstimate(
          distanceKm: km,
          fareMin: floor,
          fareMax: estimate.estimatedFare * 1.5,
          fareEstimate: estimate.estimatedFare,
        );
      } catch (_) {
        // Keep whatever the user has; the server still validates on submit.
      }
    } finally {
      if (mounted) setState(() => _estimatingFare = false);
    }
  }

  void _applyEstimate({
    required double distanceKm,
    double? fareMin,
    double? fareMax,
    double? fareEstimate,
  }) {
    setState(() {
      _distanceKm = distanceKm;
      _fareMin = fareMin == null ? null : double.parse(fareMin.toStringAsFixed(0));
      _fareMax = fareMax == null ? null : double.parse(fareMax.toStringAsFixed(0));
      _fareEstimate = fareEstimate;
      if (_fare.text.trim().isEmpty && fareEstimate != null) {
        _fare.text = fareEstimate.toStringAsFixed(0);
      }
    });
  }

  Future<void> _findDriver() async {
    final origin = _originPlace?.name ?? _origin.text.trim();
    final destination = _destinationPlace?.name ?? _destination.text.trim();
    if (origin.isEmpty || destination.isEmpty) {
      HaiderToast.show(
        context,
        'Add a pickup point and a destination.',
        kind: HaiderStatusKind.warning,
      );
      return;
    }
    final fare = double.tryParse(_fare.text.trim());
    if (fare != null &&
        _fareMin != null &&
        _fareMax != null &&
        (fare < _fareMin! || fare > _fareMax!)) {
      HaiderToast.show(
        context,
        'Fare must be between Rs ${_fareMin!.toStringAsFixed(0)} and '
        'Rs ${_fareMax!.toStringAsFixed(0)} for this distance.',
        kind: HaiderStatusKind.warning,
      );
      return;
    }
    await _run(() async {
      await ref.read(hailRepoProvider).createHail(
            originText: origin,
            destinationText: destination,
            originLat: _originPlace?.lat ?? _lat,
            originLng: _originPlace?.lon ?? _lng,
            destinationLat: _destinationPlace?.lat,
            destinationLng: _destinationPlace?.lon,
            seats: _seats,
            offeredFare: double.tryParse(_fare.text.trim()),
            tripType: _tripType,
          );
    });
  }

  Future<void> _acceptBid(HailBid bid) async {
    await _run(() async {
      final match = await ref.read(hailRepoProvider).acceptBid(bid.id);
      _matchedDriver = bid.driver?.name;
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          icon: Icon(CupertinoIcons.checkmark_circle_fill, color: context.haider.primary),
          title: Text('${bid.driver?.name ?? 'Driver'} is on the way'),
          content: Text(
            'Fare agreed: ${_rs(bid.fare ?? _myHail?.offeredFare)}. '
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
    });
  }

  Future<void> _placeBid(HailRequest hail) async {
    final fare = TextEditingController(
      text: (hail.offeredFare ?? 0).toStringAsFixed(0),
    );
    final message = TextEditingController();
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Bid on ${hail.rider?.name ?? 'this request'}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Rider offers ${_rs(hail.offeredFare)} - accept it or counter.',
              style: HaiderText.small.copyWith(color: context.haider.inkMuted),
            ),
            const SizedBox(height: HaiderSpacing.s12),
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
    final fareText = fare.text;
    final messageText = message.text;
    fare.dispose();
    message.dispose();
    if (result != true || !mounted) return;
    final bidFare = double.tryParse(fareText.trim());
    if (bidFare != null &&
        hail.fareMin != null &&
        hail.fareMax != null &&
        (bidFare < hail.fareMin! || bidFare > hail.fareMax!)) {
      HaiderToast.show(
        context,
        'Bid must be between Rs ${hail.fareMin!.toStringAsFixed(0)} and '
        'Rs ${hail.fareMax!.toStringAsFixed(0)}.',
        kind: HaiderStatusKind.warning,
      );
      return;
    }
    await _run(() async {
      await ref.read(hailRepoProvider).placeBid(
            hailId: hail.id,
            fare: bidFare,
            message: messageText.trim(),
          );
    });
  }

  /// Rider negotiation: change the offered fare while drivers are bidding.
  Future<void> _negotiate(HailRequest hail) async {
    final value = await showFareDialog(
      context,
      current: hail.offeredFare ?? hail.fareEstimate,
      min: hail.fareMin,
      max: hail.fareMax,
    );
    if (value == null || !mounted) return;
    await _run(
      () => ref.read(hailRepoProvider).updateHailFare(hail.id, value),
    );
  }

  Future<void> _toggleOnline(bool value) async {
    if (value) {
      final confirmed = await confirmGoLive(context);
      if (!confirmed || !mounted) return;
      if (_lat == null) {
        await _locate();
        if (!mounted) return;
      }
      if (_lat == null) {
        HaiderToast.show(
          context,
          'Location is off. Turn on GPS and allow location to go online.',
          kind: HaiderStatusKind.warning,
        );
        return;
      }
    }
    await _run(() async {
      final notifier = ref.read(myPresenceProvider.notifier);
      if (value) {
        await notifier.goOnline(
          lat: _lat!,
          lng: _lng!,
          vehicleType: _vehicleType,
          seatsAvailable: _driverSeats,
        );
      } else {
        await notifier.goOffline();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = context.haider;
    final me = ref.watch(authProvider);
    final canDrive = driverCanPost(me);
    final online = ref.watch(myPresenceProvider).valueOrNull?.online ?? false;
    // Never mutate state during build: if the account lost driver access,
    // just render the rider side.
    final mode = !canDrive && _mode == _Mode.driver ? _Mode.rider : _mode;
    return Scaffold(
      appBar: AppBar(title: const Text('Ride now')),
      body: ListView(
        padding: const EdgeInsets.all(HaiderSpacing.s16),
        children: [
          CupertinoSlidingSegmentedControl<_Mode>(
            groupValue: mode,
            backgroundColor: p.surfaceHigh,
            thumbColor: p.surface,
            children: {
              _Mode.rider: _segment('Rider', CupertinoIcons.person_fill, p),
              _Mode.driver: _segment('Driver', CupertinoIcons.car_fill, p),
            },
            onValueChanged: (mode) {
              if (mode == null) return;
              if (mode == _Mode.driver && !canDrive) {
                ensureCanPostRide(context, ref);
                return;
              }
              setState(() => _mode = mode);
              _refresh();
            },
          ),
          const SizedBox(height: HaiderSpacing.s16),
          if (_error != null) ...[
            Text(
              _error!,
              style: HaiderText.small.copyWith(
                color: HaiderStatus.of(HaiderStatusKind.danger, p),
              ),
            ),
            const SizedBox(height: HaiderSpacing.s8),
          ],
          if (_loading && _myHail == null && _nearbyHails.isEmpty)
            const Padding(
              padding: EdgeInsets.all(HaiderSpacing.s24),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (mode == _Mode.rider)
            ..._riderView(p)
          else
            ..._driverView(p, canDrive, online),
          const SizedBox(height: HaiderSpacing.s24),
          Text(
            mode == _Mode.rider
                ? 'Nearby drivers update live while they stay online.'
                : 'Your presence refreshes automatically while you are online.',
            style: HaiderText.small.copyWith(color: p.inkMuted),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  Widget _segment(String label, IconData icon, HaiderPalette p) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: p.ink),
            const SizedBox(width: 6),
            Text(
              label,
              style: HaiderText.small.copyWith(
                color: p.ink,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      );

  List<Widget> _riderView(HaiderPalette p) {
    final hail = _myHail;
    if (hail != null && hail.isMatched) {
      return [
        _card(
          p,
          icon: CupertinoIcons.checkmark_circle_fill,
          title: 'Driver confirmed',
          subtitle:
              '${_matchedDriver ?? 'Your driver'} accepted - agreed fare ${_rs(hail.acceptedFare)}.',
          child: Column(
            children: [
              Pill(
                label: 'Open chat',
                icon: CupertinoIcons.chat_bubble_2_fill,
                onPressed: hail.rideStatusId == null
                    ? null
                    : () => Navigator.pushNamed(
                          context,
                          '/chat',
                          arguments: hail.rideStatusId,
                        ),
              ),
              const SizedBox(height: HaiderSpacing.s8),
              Pill.secondary(
                label: 'View ride',
                onPressed: hail.rideStatusId == null
                    ? null
                    : () => Navigator.pushNamed(
                          context,
                          '/status',
                          arguments: hail.rideStatusId,
                        ),
              ),
            ],
          ),
        ),
      ];
    }
    if (hail != null && hail.isSearching) {
      return [
        _card(
          p,
          icon: CupertinoIcons.location_fill,
          title: 'Searching for drivers nearby',
          subtitle:
              '${hail.originText} → ${hail.destinationText} · ${hail.seats} seat${hail.seats == 1 ? '' : 's'} · ${hail.offeredFare == null ? 'Open fare' : _rs(hail.offeredFare)}',
          child: Row(
            children: [
              const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: HaiderSpacing.s8),
              Expanded(
                child: Text(
                  '${_nearbyDrivers.length} driver${_nearbyDrivers.length == 1 ? '' : 's'} online nearby',
                  style: HaiderText.small.copyWith(color: p.inkMuted),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: HaiderSpacing.s8),
        Pill.secondary(
          label: 'Change fare',
          icon: CupertinoIcons.pencil,
          onPressed: _busy ? null : () => _negotiate(hail),
        ),
        if (hail.bids.isEmpty)
          _card(
            p,
            icon: CupertinoIcons.hourglass,
            title: 'Waiting for bids',
            subtitle: 'Drivers nearby will send their fare in a moment.',
          )
        else ...[
          Padding(
            padding: const EdgeInsets.only(top: HaiderSpacing.s16, bottom: HaiderSpacing.s8),
            child: Text('${hail.bids.length} bid${hail.bids.length == 1 ? '' : 's'}',
                style: HaiderText.section),
          ),
          ...hail.bids.map((bid) => _bidCard(p, bid)),
        ],
        const SizedBox(height: HaiderSpacing.s8),
        Pill.danger(
          label: 'Cancel request',
          onPressed: _busy
              ? null
              : () => _run(() => ref.read(hailRepoProvider).cancelHail(hail.id)),
        ),
      ];
    }

    return [
      _card(
        p,
        icon: CupertinoIcons.location_north,
        title: 'Where to?',
        subtitle: 'A driver near you sees the request and bids their fare.',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _PlaceRow(
              label: 'Pickup',
              hint: 'Search or pick on the map',
              value: _originPlace?.name,
              color: p.primary,
              onTap: () => _pickPlace(origin: true),
            ),
            const SizedBox(height: HaiderSpacing.s8),
            _PlaceRow(
              label: 'Destination',
              hint: 'Search or pick on the map',
              value: _destinationPlace?.name,
              color: p.accent,
              onTap: () => _pickPlace(origin: false),
            ),
            const SizedBox(height: HaiderSpacing.s12),
            _SeatRow(
              seats: _seats,
              max: 6,
              onChanged: (n) => setState(() => _seats = n),
            ),
            const SizedBox(height: HaiderSpacing.s12),
            MoneyStepper(
              label: 'Your fare (Rs, optional)',
              hint: 'Let drivers bid, or name your price',
              controller: _fare,
              min: _fareMin,
              max: _fareMax,
            ),
            if (_distanceKm != null) ...[
              const SizedBox(height: HaiderSpacing.s8),
              Container(
                padding: const EdgeInsets.all(HaiderSpacing.s12),
                decoration: BoxDecoration(
                  color: p.surfaceHigh,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Icon(CupertinoIcons.location_fill, size: 16, color: p.inkMuted),
                    const SizedBox(width: HaiderSpacing.s8),
                    Expanded(
                      child: Text(
                        _estimatingFare
                            ? 'Calculating distance and fare…'
                            : '${_distanceKm!.toStringAsFixed(1)} km · '
                                'estimate Rs ${_fareEstimate?.toStringAsFixed(0) ?? '-'} · '
                                'allowed Rs ${_fareMin?.toStringAsFixed(0) ?? '-'} - Rs ${_fareMax?.toStringAsFixed(0) ?? '-'}',
                        style: HaiderText.small.copyWith(color: p.inkMuted),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: HaiderSpacing.s12),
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
                if (t != null) setState(() => _tripType = t);
              },
            ),
            const SizedBox(height: HaiderSpacing.s16),
            Pill(
              label: 'Find a driver',
              icon: CupertinoIcons.search,
              loading: _busy,
              onPressed: _busy ? null : _findDriver,
            ),
          ],
        ),
      ),
      if (_nearbyDrivers.isNotEmpty) ...[
        Padding(
          padding: const EdgeInsets.only(top: HaiderSpacing.s16, bottom: HaiderSpacing.s8),
          child: Text(
            '${_nearbyDrivers.length} driver${_nearbyDrivers.length == 1 ? '' : 's'} nearby',
            style: HaiderText.section,
          ),
        ),
        ..._nearbyDrivers.take(6).map((driver) => _driverTile(p, driver)),
      ],
    ];
  }

  List<Widget> _driverView(HaiderPalette p, bool canDrive, bool online) {
    if (!canDrive) {
      return [
        _card(
          p,
          icon: CupertinoIcons.checkmark_shield,
          title: "You're not a verified driver yet",
          subtitle: 'Get verified in 2 minutes, then go online and take ride requests.',
          child: Pill(
            label: 'Open Driver centre',
            onPressed: () => Navigator.pushNamed(context, '/driver'),
          ),
        ),
      ];
    }
    return [
      _card(
        p,
        icon: CupertinoIcons.car_fill,
        title: online ? "You're online" : "You're offline",
        subtitle: online
            ? 'Requests near you appear below with the rider fare.'
            : 'Go online to see ride requests near you.',
        child: Column(
          children: [
            Row(
              children: [
                if (online) ...[
                  const LiveDot(),
                  const SizedBox(width: 8),
                ],
                Expanded(child: Text('Driver mode', style: HaiderText.body)),
                CupertinoSwitch(value: online, onChanged: _toggleOnline),
              ],
            ),
            const SizedBox(height: HaiderSpacing.s8),
            _SeatRow(
              seats: _driverSeats,
              max: 6,
              label: 'Seats in your vehicle',
              onChanged: (n) {
                setState(() => _driverSeats = n);
                if (online) _refresh();
              },
            ),
          ],
        ),
      ),
      if (online) ...[
        Padding(
          padding: const EdgeInsets.only(top: HaiderSpacing.s16, bottom: HaiderSpacing.s8),
          child: Text(
            '${_nearbyHails.length} request${_nearbyHails.length == 1 ? '' : 's'} nearby',
            style: HaiderText.section,
          ),
        ),
        if (_nearbyHails.isEmpty)
          _card(
            p,
            icon: CupertinoIcons.hourglass,
            title: 'No requests yet',
            subtitle: 'Stay online - riders nearby will show up here.',
          )
        else
          ..._nearbyHails.map((hail) => _hailCard(p, hail)),
      ],
    ];
  }

  Widget _card(
    HaiderPalette p, {
    required IconData icon,
    required String title,
    required String subtitle,
    Widget? child,
  }) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(HaiderSpacing.s16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: p.primarySoft,
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Icon(icon, size: 20, color: p.primary),
                ),
                const SizedBox(width: HaiderSpacing.s12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: HaiderText.section),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: HaiderText.small.copyWith(color: p.inkMuted),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (child != null) ...[
              const SizedBox(height: HaiderSpacing.s16),
              child,
            ],
          ],
        ),
      ),
    );
  }

  Widget _bidCard(HaiderPalette p, HailBid bid) {
    final driver = bid.driver;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(HaiderSpacing.s12),
        child: Row(
          children: [
            if (driver != null) UserAvatar(user: driver),
            const SizedBox(width: HaiderSpacing.s12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    driver?.name ?? 'Driver',
                    style: HaiderText.body.copyWith(fontWeight: FontWeight.w600),
                  ),
                  Text(
                    driver != null && driver.ratingCount > 0
                        ? '${driver.rating.toStringAsFixed(1)} · ${driver.tripCount} trips'
                        : 'New driver',
                    style: HaiderText.small.copyWith(color: p.inkMuted),
                  ),
                  if (bid.message.isNotEmpty)
                    Text(bid.message,
                        style: HaiderText.small.copyWith(color: p.inkMuted)),
                ],
              ),
            ),
            const SizedBox(width: HaiderSpacing.s8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  _rs(bid.fare),
                  style: HaiderText.section.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Pill(
                  label: 'Accept',
                  expand: false,
                  onPressed: _busy ? null : () => _acceptBid(bid),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _driverTile(HaiderPalette p, DriverPresence driver) {
    final user = driver.driver;
    return Card(
      margin: const EdgeInsets.only(bottom: HaiderSpacing.s8),
      child: Padding(
        padding: const EdgeInsets.all(HaiderSpacing.s12),
        child: Row(
          children: [
            if (user != null) UserAvatar(user: user),
            const SizedBox(width: HaiderSpacing.s12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    user?.name ?? 'Driver',
                    style: HaiderText.body.copyWith(fontWeight: FontWeight.w600),
                  ),
                  Text(
                    '${driver.vehicleType} · ${driver.seatsAvailable} seat${driver.seatsAvailable == 1 ? '' : 's'}',
                    style: HaiderText.small.copyWith(color: p.inkMuted),
                  ),
                ],
              ),
            ),
            if (driver.distanceKm != null)
              Text(
                '${driver.distanceKm!.toStringAsFixed(1)} km',
                style: HaiderText.small.copyWith(color: p.inkMuted),
              ),
          ],
        ),
      ),
    );
  }

  Widget _hailCard(HaiderPalette p, HailRequest hail) {
    final rider = hail.rider;
    final myBid = hail.bids.isEmpty ? null : hail.bids.first;
    return Card(
      margin: const EdgeInsets.only(bottom: HaiderSpacing.s8),
      child: Padding(
        padding: const EdgeInsets.all(HaiderSpacing.s16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (rider != null) UserAvatar(user: rider),
                const SizedBox(width: HaiderSpacing.s12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        rider?.name ?? 'Rider',
                        style: HaiderText.body.copyWith(fontWeight: FontWeight.w600),
                      ),
                      Text(
                        rider != null && rider.ratingCount > 0
                            ? '${rider.rating.toStringAsFixed(1)} · ${rider.tripCount} trips'
                            : 'New traveller',
                        style: HaiderText.small.copyWith(color: p.inkMuted),
                      ),
                    ],
                  ),
                ),
                Text(
                  _rs(hail.offeredFare),
                  style: HaiderText.section.copyWith(fontWeight: FontWeight.w700),
                ),
              ],
            ),
            const SizedBox(height: HaiderSpacing.s8),
            Text('${hail.originText} → ${hail.destinationText}',
                style: HaiderText.small),
            const SizedBox(height: HaiderSpacing.s4),
            Text(
              '${hail.seats} seat${hail.seats == 1 ? '' : 's'}'
              '${hail.distanceKm == null ? '' : ' · ${hail.distanceKm!.toStringAsFixed(1)} km away'}'
              '${hail.tripType == TripType.twoWay ? ' · Round trip' : ''}',
              style: HaiderText.small.copyWith(color: p.inkMuted),
            ),
            const SizedBox(height: HaiderSpacing.s12),
            Row(
              children: [
                Expanded(
                  child: Text(
                    myBid == null
                        ? 'No bid yet'
                        : 'Your bid: ${_rs(myBid.fare)}',
                    style: HaiderText.small.copyWith(color: p.inkMuted),
                  ),
                ),
                Pill(
                  label: myBid == null ? 'Place bid' : 'Improve bid',
                  expand: false,
                  onPressed: _busy ? null : () => _placeBid(hail),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Round - / + seat control shared by the rider and driver cards.
class _SeatRow extends StatelessWidget {
  const _SeatRow({
    required this.seats,
    required this.max,
    required this.onChanged,
    this.label = 'Seats',
  });

  final int seats;
  final int max;
  final ValueChanged<int> onChanged;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(child: Text(label, style: HaiderText.body)),
        _StepButton(
          icon: CupertinoIcons.minus,
          onTap: seats > 1 ? () => onChanged(seats - 1) : null,
        ),
        SizedBox(
          width: 34,
          child: Center(child: Text('$seats', style: HaiderText.title)),
        ),
        _StepButton(
          icon: CupertinoIcons.plus,
          onTap: seats < max ? () => onChanged(seats + 1) : null,
        ),
      ],
    );
  }
}

class _StepButton extends StatelessWidget {
  const _StepButton({required this.icon, this.onTap});

  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.haider;
    final enabled = onTap != null;
    return InkWell(
      onTap: onTap,
      customBorder: const CircleBorder(),
      child: Container(
        width: 32,
        height: 32,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: enabled ? p.primary : p.surfaceHigh,
        ),
        child: Icon(
          icon,
          size: 17,
          color: enabled ? p.background : p.inkMuted,
        ),
      ),
    );
  }
}

/// iOS-style location row: colored dot, label/value, chevron. It opens the
/// map + search picker, so a location is never typed blindly.
class _PlaceRow extends StatelessWidget {
  const _PlaceRow({
    required this.label,
    required this.hint,
    required this.color,
    required this.onTap,
    this.value,
  });

  final String label;
  final String hint;
  final Color color;
  final VoidCallback onTap;
  final String? value;

  @override
  Widget build(BuildContext context) {
    final p = context.haider;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: HaiderSpacing.s12,
          vertical: HaiderSpacing.s12,
        ),
        decoration: BoxDecoration(
          color: p.surfaceHigh,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(shape: BoxShape.circle, color: color),
            ),
            const SizedBox(width: HaiderSpacing.s12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: HaiderText.label.copyWith(color: p.inkMuted),
                  ),
                  Text(
                    value ?? hint,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: HaiderText.body.copyWith(
                      color: value == null ? p.inkMuted : p.ink,
                    ),
                  ),
                ],
              ),
            ),
            Icon(CupertinoIcons.chevron_right, size: 18, color: p.inkMuted),
          ],
        ),
      ),
    );
  }
}
