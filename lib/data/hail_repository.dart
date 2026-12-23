import 'dart:math' as math;

import '../models/models.dart';
import 'api_client.dart';
import 'api_mappers.dart';
import 'repositories.dart';

/// Ride-now (inDrive-style) data: driver presence and the hail/bid flow.
abstract class HailRepository {
  /// Online drivers near a point, closest first.
  Future<List<DriverPresence>> nearbyDrivers({
    required double lat,
    required double lng,
  });

  Future<DriverPresence?> myPresence();
  Future<void> goOnline({
    required double lat,
    required double lng,
    String vehicleType = 'car',
    int seatsAvailable = 1,
  });
  Future<void> goOffline();

  Future<HailRequest> createHail({
    required String originText,
    required String destinationText,
    double? originLat,
    double? originLng,
    double? destinationLat,
    double? destinationLng,
    int seats = 1,
    double? offeredFare,
    TripType tripType = TripType.oneWay,
  });

  /// My live request with every bid, or null.
  Future<HailRequest?> myHail();
  Future<void> cancelHail(String id);

  /// Rider negotiation: change the offered fare while searching.
  Future<HailRequest> updateHailFare(String id, double fare);

  /// Distance + fare band for a route: the same numbers the server
  /// validates rider offers and driver bids against.
  Future<HailEstimate> estimateHail({
    required double originLat,
    required double originLng,
    required double destinationLat,
    required double destinationLng,
  });

  /// Searching requests near me (driver mode).
  Future<List<HailRequest>> nearbyHails();

  Future<HailBid> placeBid({
    required String hailId,
    double? fare,
    String message = '',
  });

  /// Rider accepts a driver bid: the pair becomes a normal ride + chat.
  Future<HailMatch> acceptBid(String bidId);
}

// --- JSON -----------------------------------------------------------------

DriverPresence _presenceFromJson(Map<String, dynamic> json) => DriverPresence(
      driver: json['driver'] == null
          ? null
          : userFromJson(json['driver'] as Map<String, dynamic>),
      lat: (json['lat'] as num?)?.toDouble() ?? 0,
      lng: (json['lng'] as num?)?.toDouble() ?? 0,
      vehicleType: json['vehicle_type'] as String? ?? 'car',
      seatsAvailable: json['seats_available'] as int? ?? 1,
      online: json['online'] as bool? ?? false,
      distanceKm: (json['distance_km'] as num?)?.toDouble(),
    );

HailBid _bidFromJson(Map<String, dynamic> json) => HailBid(
      id: json['id'] as String,
      hailId: json['hail_id'] as String,
      driver: json['driver'] == null
          ? null
          : userFromJson(json['driver'] as Map<String, dynamic>),
      fare: (json['fare'] as num?)?.toDouble(),
      message: json['message'] as String? ?? '',
      status: json['status'] as String? ?? 'offered',
      createdAt: DateTime.parse(json['created_at'] as String),
    );

HailRequest _hailFromJson(Map<String, dynamic> json) => HailRequest(
      id: json['id'] as String,
      rider: json['rider'] == null
          ? null
          : userFromJson(json['rider'] as Map<String, dynamic>),
      originText: json['origin_text'] as String? ?? '',
      destinationText: json['destination_text'] as String? ?? '',
      seats: json['seats'] as int? ?? 1,
      offeredFare: (json['offered_fare'] as num?)?.toDouble(),
      tripType: TripType.fromApi(json['trip_type'] as String?),
      status: json['status'] as String? ?? 'searching',
      createdAt: DateTime.parse(json['created_at'] as String),
      expiresAt: DateTime.parse(json['expires_at'] as String),
      bids: ((json['bids'] as List?) ?? const [])
          .map((b) => _bidFromJson(b as Map<String, dynamic>))
          .toList(),
      distanceKm: (json['distance_km'] as num?)?.toDouble(),
      originLat: (json['origin_lat'] as num?)?.toDouble(),
      originLng: (json['origin_lng'] as num?)?.toDouble(),
      destinationLat: (json['destination_lat'] as num?)?.toDouble(),
      destinationLng: (json['destination_lng'] as num?)?.toDouble(),
      fareMin: (json['fare_min'] as num?)?.toDouble(),
      fareMax: (json['fare_max'] as num?)?.toDouble(),
      fareEstimate: (json['fare_estimate'] as num?)?.toDouble(),
      rideStatusId: json['ride_status_id'] as String?,
      acceptedFare: (json['accepted_fare'] as num?)?.toDouble(),
    );

// --- API ------------------------------------------------------------------

class ApiHailRepository implements HailRepository {
  ApiHailRepository(this.client);

  final ApiClient client;

  @override
  Future<List<DriverPresence>> nearbyDrivers({
    required double lat,
    required double lng,
  }) async {
    final data = await client.get(
      '/presence/nearby.php',
      query: {'lat': '$lat', 'lng': '$lng'},
    ) as List;
    return data
        .map((e) => _presenceFromJson(e as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<DriverPresence?> myPresence() async {
    final data = await client.get('/presence/mine.php');
    return data == null
        ? null
        : _presenceFromJson(data as Map<String, dynamic>);
  }

  @override
  Future<void> goOnline({
    required double lat,
    required double lng,
    String vehicleType = 'car',
    int seatsAvailable = 1,
  }) async {
    await client.post('/presence/online.php', body: {
      'lat': lat,
      'lng': lng,
      'vehicle_type': vehicleType,
      'seats_available': seatsAvailable,
    });
  }

  @override
  Future<void> goOffline() => client.post('/presence/offline.php');

  @override
  Future<HailRequest> createHail({
    required String originText,
    required String destinationText,
    double? originLat,
    double? originLng,
    double? destinationLat,
    double? destinationLng,
    int seats = 1,
    double? offeredFare,
    TripType tripType = TripType.oneWay,
  }) async {
    final data = await client.post('/hail/create.php', body: {
      'origin_text': originText,
      'destination_text': destinationText,
      if (originLat != null) 'origin_lat': originLat,
      if (originLng != null) 'origin_lng': originLng,
      if (destinationLat != null) 'destination_lat': destinationLat,
      if (destinationLng != null) 'destination_lng': destinationLng,
      'seats': seats,
      if (offeredFare != null) 'offered_fare': offeredFare,
      'trip_type': tripType.apiName,
    }) as Map<String, dynamic>;
    return _hailFromJson(data);
  }

  @override
  Future<HailRequest?> myHail() async {
    final data = await client.get('/hail/mine.php');
    return data == null ? null : _hailFromJson(data as Map<String, dynamic>);
  }

  @override
  Future<void> cancelHail(String id) => client.post('/hail/cancel.php?id=$id');

  @override
  Future<HailRequest> updateHailFare(String id, double fare) async {
    final data = await client.post(
      '/hail/update.php?id=$id',
      body: {'offered_fare': fare},
    ) as Map<String, dynamic>;
    return _hailFromJson(data);
  }

  @override
  Future<HailEstimate> estimateHail({
    required double originLat,
    required double originLng,
    required double destinationLat,
    required double destinationLng,
  }) async {
    final data = await client.get(
      '/hail/estimate.php',
      query: {
        'origin_lat': '$originLat',
        'origin_lng': '$originLng',
        'destination_lat': '$destinationLat',
        'destination_lng': '$destinationLng',
      },
    ) as Map<String, dynamic>;
    return HailEstimate(
      distanceKm: (data['distance_km'] as num).toDouble(),
      fareMin: (data['fare_min'] as num?)?.toDouble(),
      fareMax: (data['fare_max'] as num?)?.toDouble(),
      fareEstimate: (data['fare_estimate'] as num?)?.toDouble(),
    );
  }

  @override
  Future<List<HailRequest>> nearbyHails() async {
    final data = await client.get('/hail/nearby.php') as List;
    return data.map((e) => _hailFromJson(e as Map<String, dynamic>)).toList();
  }

  @override
  Future<HailBid> placeBid({
    required String hailId,
    double? fare,
    String message = '',
  }) async {
    final data = await client.post('/hail/bid.php', body: {
      'hail_id': hailId,
      if (fare != null) 'fare': fare,
      'message': message,
    }) as Map<String, dynamic>;
    return _bidFromJson(data);
  }

  @override
  Future<HailMatch> acceptBid(String bidId) async {
    final data = await client.post(
      '/hail/accept.php',
      body: {'bid_id': bidId},
    ) as Map<String, dynamic>;
    return HailMatch(
      rideStatusId: data['ride_status_id'] as String,
      chatId: data['chat_id'] as String,
    );
  }
}

// --- Demo -----------------------------------------------------------------

/// In-memory version so the UI works without a server. It reuses the demo
/// ride data for users and creates a ride when a bid is accepted.
class DemoHailRepository implements HailRepository {
  DemoHailRepository(this.rides, this.currentUser);

  final DemoRideRepository rides;
  final AppUser? Function() currentUser;

  final Map<String, DriverPresence> _presence = {};
  final List<HailRequest> _hails = [];
  final Map<String, List<HailBid>> _bids = {};
  int _seq = 0;

  String _id(String prefix) =>
      '$prefix-${++_seq}-${DateTime.now().millisecondsSinceEpoch}';

  @override
  Future<List<DriverPresence>> nearbyDrivers({
    required double lat,
    required double lng,
  }) async {
    return _presence.values.where((d) => d.online).toList();
  }

  @override
  Future<DriverPresence?> myPresence() async {
    final me = currentUser();
    return me == null ? null : _presence[me.id];
  }

  @override
  Future<void> goOnline({
    required double lat,
    required double lng,
    String vehicleType = 'car',
    int seatsAvailable = 1,
  }) async {
    final me = currentUser();
    if (me == null) throw StateError('Sign in first.');
    _presence[me.id] = DriverPresence(
      driver: me,
      lat: lat,
      lng: lng,
      vehicleType: vehicleType,
      seatsAvailable: seatsAvailable,
      online: true,
    );
  }

  @override
  Future<void> goOffline() async {
    final me = currentUser();
    final existing = me == null ? null : _presence[me.id];
    if (existing == null) return;
    _presence[existing.driver!.id] = DriverPresence(
      driver: existing.driver,
      lat: existing.lat,
      lng: existing.lng,
      vehicleType: existing.vehicleType,
      seatsAvailable: existing.seatsAvailable,
      online: false,
    );
  }

  @override
  Future<HailRequest> createHail({
    required String originText,
    required String destinationText,
    double? originLat,
    double? originLng,
    double? destinationLat,
    double? destinationLng,
    int seats = 1,
    double? offeredFare,
    TripType tripType = TripType.oneWay,
  }) async {
    final me = currentUser();
    if (me == null) throw StateError('Sign in first.');
    _hails.removeWhere((h) => h.rider?.id == me.id && h.isSearching);
    final hail = HailRequest(
      id: _id('hail'),
      rider: me,
      originText: originText,
      destinationText: destinationText,
      seats: seats,
      offeredFare: offeredFare,
      tripType: tripType,
      createdAt: DateTime.now(),
      expiresAt: DateTime.now().add(const Duration(minutes: 30)),
    );
    _hails.add(hail);
    return hail;
  }

  @override
  Future<HailRequest?> myHail() async {
    final me = currentUser();
    if (me == null) return null;
    for (final hail in _hails.reversed) {
      if (hail.rider?.id == me.id && hail.status != 'cancelled') {
        return HailRequest(
          id: hail.id,
          rider: hail.rider,
          originText: hail.originText,
          destinationText: hail.destinationText,
          seats: hail.seats,
          offeredFare: hail.offeredFare,
          tripType: hail.tripType,
          status: hail.status,
          createdAt: hail.createdAt,
          expiresAt: hail.expiresAt,
          bids: _bids[hail.id] ?? const [],
          rideStatusId: hail.rideStatusId,
          acceptedFare: hail.acceptedFare,
        );
      }
    }
    return null;
  }

  @override
  Future<void> cancelHail(String id) async {
    final i = _hails.indexWhere((h) => h.id == id);
    if (i < 0) return;
    final h = _hails[i];
    _hails[i] = HailRequest(
      id: h.id,
      rider: h.rider,
      originText: h.originText,
      destinationText: h.destinationText,
      seats: h.seats,
      offeredFare: h.offeredFare,
      tripType: h.tripType,
      status: 'cancelled',
      createdAt: h.createdAt,
      expiresAt: h.expiresAt,
    );
  }

  @override
  Future<HailRequest> updateHailFare(String id, double fare) async {
    final i = _hails.indexWhere((h) => h.id == id);
    if (i < 0) throw StateError('Request not found.');
    final h = _hails[i];
    final updated = HailRequest(
      id: h.id,
      rider: h.rider,
      originText: h.originText,
      destinationText: h.destinationText,
      seats: h.seats,
      offeredFare: fare,
      tripType: h.tripType,
      status: h.status,
      createdAt: h.createdAt,
      expiresAt: h.expiresAt,
      bids: _bids[h.id] ?? const [],
      fareMin: h.fareMin,
      fareMax: h.fareMax,
      fareEstimate: h.fareEstimate,
    );
    _hails[i] = updated;
    return updated;
  }

  @override
  Future<List<HailRequest>> nearbyHails() async {
    final me = currentUser();
    return _hails
        .where((h) => h.isSearching && h.rider?.id != me?.id)
        .toList();
  }

  @override
  Future<HailBid> placeBid({
    required String hailId,
    double? fare,
    String message = '',
  }) async {
    final me = currentUser();
    if (me == null) throw StateError('Sign in first.');
    final bid = HailBid(
      id: _id('bid'),
      hailId: hailId,
      driver: me,
      fare: fare,
      message: message,
      createdAt: DateTime.now(),
    );
    final list = _bids.putIfAbsent(hailId, () => []);
    list.removeWhere((b) => b.driver?.id == me.id);
    list.add(bid);
    return bid;
  }

  @override
  Future<HailEstimate> estimateHail({
    required double originLat,
    required double originLng,
    required double destinationLat,
    required double destinationLng,
  }) async {
    final km = _km(originLat, originLng, destinationLat, destinationLng);
    final estimate = km < 1 ? 150.0 : 100 + km * 35;
    final floor = estimate * 0.7 < 150 ? 150.0 : estimate * 0.7;
    return HailEstimate(
      distanceKm: double.parse(km.toStringAsFixed(2)),
      fareMin: double.parse(floor.toStringAsFixed(0)),
      fareMax: double.parse((estimate * 1.5).toStringAsFixed(0)),
      fareEstimate: double.parse(estimate.toStringAsFixed(0)),
    );
  }

  double _km(double lat1, double lon1, double lat2, double lon2) {
    const earth = 6371.0;
    final dLat = (lat2 - lat1) * math.pi / 180;
    final dLon = (lon2 - lon1) * math.pi / 180;
    final a = math.pow(math.sin(dLat / 2), 2) +
        math.cos(lat1 * math.pi / 180) *
            math.cos(lat2 * math.pi / 180) *
            math.pow(math.sin(dLon / 2), 2);
    return earth * 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
  }

  @override
  Future<HailMatch> acceptBid(String bidId) async {
    final hail = _hails.firstWhere(
      (h) => (_bids[h.id] ?? const []).any((b) => b.id == bidId),
      orElse: () => throw StateError('Bid not found.'),
    );
    final bid = _bids[hail.id]!.firstWhere((b) => b.id == bidId);
    final driver = bid.driver;
    if (driver == null) throw StateError('Driver not found.');
    final ride = await rides.postStatus(
      RideStatus(
        id: '',
        userId: driver.id,
        originText: hail.originText,
        destinationText: hail.destinationText,
        departureTime: DateTime.now().add(const Duration(minutes: 15)),
        companionLimit: hail.seats,
        companionsAccepted: hail.seats,
        hasVehicle: true,
        askedFare: bid.fare ?? hail.offeredFare,
        state: RideStatusState.full,
        createdAt: DateTime.now(),
      ),
    );
    final index = _hails.indexWhere((h) => h.id == hail.id);
    _hails[index] = HailRequest(
      id: hail.id,
      rider: hail.rider,
      originText: hail.originText,
      destinationText: hail.destinationText,
      seats: hail.seats,
      offeredFare: hail.offeredFare,
      tripType: hail.tripType,
      status: 'matched',
      createdAt: hail.createdAt,
      expiresAt: hail.expiresAt,
      rideStatusId: ride.id,
      acceptedFare: bid.fare ?? hail.offeredFare,
    );
    return HailMatch(rideStatusId: ride.id, chatId: '');
  }
}
