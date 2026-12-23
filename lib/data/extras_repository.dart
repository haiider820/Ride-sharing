import '../models/models.dart';
import 'api_client.dart';
import 'api_mappers.dart';
import 'repositories.dart';

/// Rider/driver/safety/admin API surface, kept separate from the core
/// ride repository. The demo implementation mirrors the server rules so
/// the UI works without a backend.
abstract class ExtrasRepository {
  Future<FareEstimate> estimateFare({
    required double distanceKm,
    double durationMinutes = 0,
    String vehicleType = 'car',
    DateTime? at,
  });
  Future<FareRule> fareRule();

  Future<Wallet> wallet({String? userId});
  /// Files a withdrawal request. Money only leaves the wallet when an
  /// admin approves it, never directly from the user's tap.
  Future<WithdrawalRequest> requestWithdrawal(double amount, {String? userId});
  Future<List<WithdrawalRequest>> myWithdrawals({String? userId});
  Future<List<WithdrawalRequest>> adminWithdrawals({String status = 'pending'});
  Future<WithdrawalRequest> decideWithdrawal(
    String id, {
    required bool approve,
    String? note,
  });
  Future<Payment> pay({
    String? rideStatusId,
    String? payeeId,
    required double amount,
    PaymentMethod method = PaymentMethod.cash,
    String? userId,
  });
  Future<List<Payment>> myPayments({String? userId});

  Future<DriverProfile> driverProfile({String? userId});
  Future<DriverProfile> applyDriver({
    required String vehicleType,
    required String vehicleModel,
    required String licenseNumber,
    String? idDocumentUrl,
    String? licenseDocumentUrl,
    String? userId,
  });
  Future<Earnings> earnings({String? userId});

  Future<SosEvent> raiseSos({
    String? rideStatusId,
    String message = '',
    String? userId,
  });
  Future<List<SosEvent>> mySos({String? userId});
  Future<void> resolveSos(String id, {String? userId});

  /// Open SOS alerts on a ride you are part of (driver or companion).
  Future<List<SosEvent>> rideSos(String rideStatusId);

  /// Trusted people saved for emergencies (max 5).
  Future<List<EmergencyContact>> emergencyContacts();
  Future<EmergencyContact> addEmergencyContact({
    required String name,
    required String phone,
    String relation = '',
  });
  Future<void> removeEmergencyContact(String id);

  /// The public share view of an SOS trip, polled for live position.
  Future<SosEvent> sosShare(String shareToken);

  /// Uploads an image and returns the stored path (`/photos/get.php?id=…`).
  /// [onProgress] is a 0..1 fraction so the button can fill with a percent.
  Future<String?> uploadAvatar(
    String filePath, {
    void Function(double progress)? onProgress,
  });
  Future<String?> uploadDriverDocument(
    String filePath,
    String kind, {
    void Function(double progress)? onProgress,
  });

  /// OSM place search (Nominatim) and live ride positions.
  Future<List<GeoPlace>> searchPlaces(String query);

  /// Name for a coordinate (used when capturing the current GPS spot).
  Future<GeoPlace?> reverseGeocode({required double lat, required double lon});
  Future<void> updateTracking({
    required String rideStatusId,
    required double lat,
    required double lng,
  });
  Future<List<TrackedPosition>> getTracking(String rideStatusId);

  Future<AdminStats> adminStats();
  Future<List<AppUser>> adminUsers({String? query});
  Future<AppUser> adminUpdateUser(
    String id, {
    UserRole? role,
    bool? isSuspended,
    bool? isDriverVerified,
    DriverStatus? driverStatus,
    double? walletBalance,
    double? walletDelta,
  });
  Future<List<AppUser>> adminDrivers({String status = 'pending'});
  Future<List<RideStatus>> adminRides({String status = 'active'});
  Future<void> adminCancelRide(String id);
  Future<List<Report>> adminReports({String status = 'open'});
  Future<void> adminResolveReport(
    String id, {
    String status = 'resolved',
    String note = '',
  });
  Future<List<SosEvent>> adminSos({String status = 'all'});
  Future<void> adminResolveSos(String id);
  Future<List<Payment>> adminPayments();
  Future<FareRule> adminFares();
  Future<FareRule> adminUpdateFares(FareRule rule);
}

// --- Demo implementation -------------------------------------------------

class DemoExtrasRepository implements ExtrasRepository {
  DemoExtrasRepository(this.rides);

  final DemoRideRepository rides;

  FareRule _rule = const FareRule(
    baseFare: 100,
    perKm: 35,
    perMinute: 2,
    minimumFare: 150,
    carMultiplier: 1.0,
    bikeMultiplier: 0.6,
    vanMultiplier: 1.4,
    peakMultiplier: 1.3,
    nightMultiplier: 1.2,
    nightStartHour: 22,
    nightEndHour: 6,
    commissionPercent: 15,
  );

  final Map<String, double> _balances = {};
  final List<Payment> _payments = [];
  final List<WithdrawalRequest> _withdrawals = [];
  final List<SosEvent> _sos = [];
  final List<EmergencyContact> _contacts = [];
  int _seq = 0;
  String _id(String p) =>
      '$p-${++_seq}-${DateTime.now().millisecondsSinceEpoch}';

  double _vehicleMult(String type) => switch (type) {
        'bike' => _rule.bikeMultiplier,
        'van' => _rule.vanMultiplier,
        _ => _rule.carMultiplier,
      };

  double _surge(DateTime? at) {
    final hour = (at ?? DateTime.now()).hour;
    final night = _rule.nightStartHour;
    final end = _rule.nightEndHour;
    final isNight = night > end ? (hour >= night || hour < end) : (hour >= night && hour < end);
    if (isNight) return _rule.nightMultiplier;
    if ((hour >= 7 && hour < 10) || (hour >= 17 && hour < 21)) {
      return _rule.peakMultiplier;
    }
    return 1.0;
  }

  @override
  Future<FareEstimate> estimateFare({
    required double distanceKm,
    double durationMinutes = 0,
    String vehicleType = 'car',
    DateTime? at,
  }) async {
    final v = _vehicleMult(vehicleType);
    final surge = _surge(at);
    final raw = (_rule.baseFare +
            distanceKm * _rule.perKm +
            durationMinutes * _rule.perMinute) *
        v *
        surge;
    final fare = raw < _rule.minimumFare * v ? _rule.minimumFare * v : raw;
    return FareEstimate(
      distanceKm: distanceKm,
      vehicleType: vehicleType,
      baseFare: _rule.baseFare,
      perKm: _rule.perKm,
      perMinute: _rule.perMinute,
      surgeMultiplier: surge,
      vehicleMultiplier: v,
      estimatedFare: double.parse(fare.toStringAsFixed(2)),
      minimumFare: _rule.minimumFare,
      commission: double.parse(
          (fare * _rule.commissionPercent / 100).toStringAsFixed(2)),
    );
  }

  @override
  Future<FareRule> fareRule() async => _rule;

  double _balance(String? userId) => _balances[userId ?? ''] ?? 0;

  @override
  Future<Wallet> wallet({String? userId}) async {
    final mine = _payments
        .where((p) => p.payerId == userId || p.payeeId == userId)
        .toList();
    return Wallet(balance: _balance(userId), payments: mine);
  }

  @override
  Future<WithdrawalRequest> requestWithdrawal(
    double amount, {
    String? userId,
  }) async {
    final key = userId ?? '';
    if (amount <= 0) throw StateError('Enter an amount to withdraw.');
    final pending = _withdrawals
        .where((w) => w.userId == key && w.isPending)
        .fold<double>(0, (sum, w) => sum + w.amount);
    if (_balance(key) - pending < amount) {
      throw StateError(
        'Not enough available balance (pending withdrawal requests count).',
      );
    }
    final request = WithdrawalRequest(
      id: _id('wdr'),
      userId: key,
      amount: amount,
      createdAt: DateTime.now(),
    );
    _withdrawals.insert(0, request);
    return request;
  }

  @override
  Future<List<WithdrawalRequest>> myWithdrawals({String? userId}) async =>
      _withdrawals.where((w) => w.userId == userId).toList();

  @override
  Future<List<WithdrawalRequest>> adminWithdrawals({
    String status = 'pending',
  }) async =>
      _withdrawals.where((w) => status == 'all' || w.status == status).toList();

  @override
  Future<WithdrawalRequest> decideWithdrawal(
    String id, {
    required bool approve,
    String? note,
  }) async {
    final index = _withdrawals.indexWhere((w) => w.id == id);
    if (index < 0) throw StateError('Withdrawal request not found.');
    final request = _withdrawals[index];
    if (!request.isPending) {
      throw StateError('This request has already been decided.');
    }
    if (approve) {
      final key = request.userId;
      if (_balance(key) < request.amount) {
        throw StateError('The user no longer has enough wallet balance.');
      }
      _balances[key] = _balance(key) - request.amount;
      _payments.add(Payment(
        id: _id('wdr'),
        payerId: key,
        amount: -request.amount,
        method: PaymentMethod.wallet,
        status: 'paid',
        reference: 'WDR-${_seq.toString().padLeft(4, '0')}',
        createdAt: DateTime.now(),
      ));
    }
    final decided = WithdrawalRequest(
      id: request.id,
      userId: request.userId,
      userName: request.userName,
      userEmail: request.userEmail,
      amount: request.amount,
      status: approve ? 'approved' : 'rejected',
      note: note,
      createdAt: request.createdAt,
      decidedAt: DateTime.now(),
    );
    _withdrawals[index] = decided;
    return decided;
  }

  @override
  Future<Payment> pay({
    String? rideStatusId,
    String? payeeId,
    required double amount,
    PaymentMethod method = PaymentMethod.cash,
    String? userId,
  }) async {
    final payer = userId ?? '';
    final commission =
        double.parse((amount * _rule.commissionPercent / 100).toStringAsFixed(2));
    if (method == PaymentMethod.wallet) {
      if (_balance(payer) < amount) {
        throw StateError('Not enough wallet balance.');
      }
      _balances[payer] = _balance(payer) - amount;
      if (payeeId != null) {
        _balances[payeeId] =
            _balance(payeeId) + (amount - commission);
      }
    }
    final payment = Payment(
      id: _id('pay'),
      rideStatusId: rideStatusId,
      payerId: payer,
      payeeId: payeeId,
      amount: amount,
      commission: commission,
      method: method,
      status: method == PaymentMethod.card ? 'pending' : 'paid',
      reference: 'PAY-${_seq.toString().padLeft(4, '0')}',
      createdAt: DateTime.now(),
    );
    _payments.add(payment);
    return payment;
  }

  @override
  Future<List<Payment>> myPayments({String? userId}) async => _payments
      .where((p) => p.payerId == userId || p.payeeId == userId)
      .toList()
      .reversed
      .toList();

  @override
  Future<DriverProfile> driverProfile({String? userId}) async {
    final user = rides.users[userId];
    return DriverProfile(
      driverStatus: user?.driverStatus ?? DriverStatus.none,
      isDriverVerified: user?.isDriverVerified ?? false,
      vehicleType: user?.vehicleType ?? 'car',
      vehicleModel: user?.vehicleModel,
    );
  }

  @override
  Future<DriverProfile> applyDriver({
    required String vehicleType,
    required String vehicleModel,
    required String licenseNumber,
    String? idDocumentUrl,
    String? licenseDocumentUrl,
    String? userId,
  }) async {
    final user = rides.users[userId];
    if (user != null) {
      rides.users[user.id] = user.copyWith(
        driverStatus: DriverStatus.pending,
        isDriverVerified: false,
        vehicleType: vehicleType,
        vehicleModel: vehicleModel,
      );
    }
    return DriverProfile(
      driverStatus: DriverStatus.pending,
      isDriverVerified: false,
      vehicleType: vehicleType,
      vehicleModel: vehicleModel,
      licenseNumber: licenseNumber,
      idDocumentUrl: idDocumentUrl,
      licenseDocumentUrl: licenseDocumentUrl,
    );
  }

  @override
  Future<Earnings> earnings({String? userId}) async {
    final paid = _payments
        .where((p) => p.payeeId == userId && p.status == 'paid')
        .toList();
    double net(Payment p) => p.amount - p.commission;
    final now = DateTime.now();
    final day = now.subtract(Duration(hours: now.hour, minutes: now.minute));
    final week = day.subtract(Duration(days: day.weekday - 1));
    return Earnings(
      today: paid
          .where((p) => p.createdAt.isAfter(day))
          .fold(0.0, (s, p) => s + net(p)),
      week: paid
          .where((p) => p.createdAt.isAfter(week))
          .fold(0.0, (s, p) => s + net(p)),
      total: paid.fold(0.0, (s, p) => s + net(p)),
      tripsCompleted: paid.length,
      commissionPaid: paid.fold(0.0, (s, p) => s + p.commission),
      recent: paid.reversed.take(20).toList(),
    );
  }

  @override
  Future<SosEvent> raiseSos({
    String? rideStatusId,
    String message = '',
    String? userId,
  }) async {
    final event = SosEvent(
      id: _id('sos'),
      userId: userId ?? '',
      rideStatusId: rideStatusId,
      message: message,
      shareToken: 'demo-${_id('share')}',
      createdAt: DateTime.now(),
    );
    _sos.add(event);
    return event;
  }

  @override
  Future<List<SosEvent>> mySos({String? userId}) async =>
      _sos.where((e) => e.userId == userId).toList().reversed.toList();

  @override
  Future<void> resolveSos(String id, {String? userId}) async {
    final i = _sos.indexWhere((e) => e.id == id);
    if (i >= 0) {
      final e = _sos[i];
      _sos[i] = SosEvent(
        id: e.id,
        userId: e.userId,
        rideStatusId: e.rideStatusId,
        message: e.message,
        shareToken: e.shareToken,
        status: 'resolved',
        createdAt: e.createdAt,
        userName: e.userName,
        lastLat: e.lastLat,
        lastLng: e.lastLng,
      );
    }
  }

  @override
  Future<List<SosEvent>> rideSos(String rideStatusId) async => _sos
      .where((e) => e.rideStatusId == rideStatusId && !e.isResolved)
      .toList();

  @override
  Future<List<EmergencyContact>> emergencyContacts() async =>
      List.of(_contacts);

  @override
  Future<EmergencyContact> addEmergencyContact({
    required String name,
    required String phone,
    String relation = '',
  }) async {
    if (_contacts.length >= 5) {
      throw StateError('You can save up to 5 emergency contacts.');
    }
    if (name.trim().isEmpty) {
      throw StateError('Contact name is required.');
    }
    if (!RegExp(r'^\+?[0-9][0-9\s\-()]{6,19}$').hasMatch(phone.trim())) {
      throw StateError('Enter a valid phone number.');
    }
    final contact = EmergencyContact(
      id: _id('contact'),
      name: name.trim(),
      phone: phone.trim(),
      relation: relation.trim(),
    );
    _contacts.add(contact);
    return contact;
  }

  @override
  Future<void> removeEmergencyContact(String id) async {
    _contacts.removeWhere((c) => c.id == id);
  }

  @override
  Future<SosEvent> sosShare(String shareToken) async {
    for (final e in _sos) {
      if (e.shareToken == shareToken) return e;
    }
    throw StateError('Share link not found.');
  }

  @override
  Future<String?> uploadAvatar(
    String filePath, {
    void Function(double progress)? onProgress,
  }) async {
    onProgress?.call(1);
    return filePath;
  }

  @override
  Future<String?> uploadDriverDocument(
    String filePath,
    String kind, {
    void Function(double progress)? onProgress,
  }) async {
    onProgress?.call(1);
    return filePath;
  }

  @override
  Future<List<GeoPlace>> searchPlaces(String query) async {
    // No network in demo mode: return the text as a zero-coordinate place
    // so the map can still show the route line between two labels.
    return [
      GeoPlace(name: query, lat: 31.5204, lon: 74.3587),
    ];
  }

  @override
  Future<GeoPlace?> reverseGeocode({
    required double lat,
    required double lon,
  }) async =>
      GeoPlace(name: 'Current location', lat: lat, lon: lon);

  final Map<String, TrackedPosition> _tracking = {};

  @override
  Future<void> updateTracking({
    required String rideStatusId,
    required double lat,
    required double lng,
  }) async {
    _tracking['$rideStatusId:demo'] = TrackedPosition(
      userId: 'demo',
      name: 'You',
      lat: lat,
      lng: lng,
      updatedAt: DateTime.now(),
    );
  }

  @override
  Future<List<TrackedPosition>> getTracking(String rideStatusId) async =>
      _tracking.entries
          .where((e) => e.key.startsWith('$rideStatusId:'))
          .map((e) => e.value)
          .toList();

  @override
  Future<AdminStats> adminStats() async {
    final paid = _payments.where((p) => p.status == 'paid').toList();
    return AdminStats(
      users: rides.users.length,
      drivers: rides.users.values.where((u) => u.isDriverVerified).length,
      pendingDrivers: rides.users.values
          .where((u) => u.driverStatus == DriverStatus.pending)
          .length,
      suspended: rides.users.values.where((u) => u.isSuspended).length,
      activeRides: rides.statuses.values
          .where((s) => s.isLive)
          .length,
      openReports: rides.reports.where((r) => r.status == 'open').length,
      openSos: _sos.where((e) => e.status != 'resolved').length,
      paymentsToday: paid.fold(0.0, (s, p) => s + p.total),
      revenueTotal: paid.fold(0.0, (s, p) => s + p.commission),
    );
  }

  @override
  Future<List<AppUser>> adminUsers({String? query}) async {
    final list = rides.users.values.toList();
    if (query == null || query.trim().isEmpty) return list;
    final q = query.toLowerCase();
    return list
        .where((u) =>
            u.name.toLowerCase().contains(q) ||
            (u.email ?? '').toLowerCase().contains(q))
        .toList();
  }

  @override
  Future<AppUser> adminUpdateUser(
    String id, {
    UserRole? role,
    bool? isSuspended,
    bool? isDriverVerified,
    DriverStatus? driverStatus,
    double? walletBalance,
    double? walletDelta,
  }) async {
    final user = rides.users[id];
    if (user == null) throw StateError('User not found.');
    if (walletBalance != null || walletDelta != null) {
      _balances[id] = walletBalance ?? (_balance(id) + (walletDelta ?? 0));
    }
    final updated = user.copyWith(
      role: role,
      isSuspended: isSuspended,
      isDriverVerified: isDriverVerified ??
          (driverStatus == DriverStatus.approved ? true : null),
      driverStatus: driverStatus,
      walletBalance: _balances[id],
    );
    rides.users[id] = updated;
    return updated;
  }

  @override
  Future<List<AppUser>> adminDrivers({String status = 'pending'}) async =>
      rides.users.values
          .where((u) => u.driverStatus.name == status)
          .toList();

  @override
  Future<List<RideStatus>> adminRides({String status = 'active'}) async {
    if (status == 'all') return rides.statuses.values.toList();
    return rides.statuses.values
        .where((s) => s.state.name == status ||
            (status == 'active' && s.isLive))
        .toList();
  }

  @override
  Future<void> adminCancelRide(String id) async {
    final s = rides.statuses[id];
    if (s != null) {
      rides.statuses[id] = s.copyWith(state: RideStatusState.cancelled);
    }
  }

  @override
  Future<List<Report>> adminReports({String status = 'open'}) async => status == 'all'
      ? List.of(rides.reports)
      : rides.reports.where((r) => r.status == status).toList();

  @override
  Future<void> adminResolveReport(
    String id, {
    String status = 'resolved',
    String note = '',
  }) async {
    final i = rides.reports.indexWhere((r) => r.id == id);
    if (i >= 0) {
      final r = rides.reports[i];
      rides.reports[i] = Report(
        id: r.id,
        reporterId: r.reporterId,
        reportedUserId: r.reportedUserId,
        rideStatusId: r.rideStatusId,
        reason: r.reason,
        details: r.details,
        status: status,
        adminNote: note,
        createdAt: r.createdAt,
      );
    }
  }

  @override
  Future<List<SosEvent>> adminSos({String status = 'all'}) async => status == 'all'
      ? List.of(_sos)
      : _sos.where((e) => e.status == status).toList();

  @override
  Future<void> adminResolveSos(String id) => resolveSos(id);

  @override
  Future<List<Payment>> adminPayments() async => _payments.reversed.toList();

  @override
  Future<FareRule> adminFares() async => _rule;

  @override
  Future<FareRule> adminUpdateFares(FareRule rule) async {
    _rule = rule;
    return _rule;
  }
}

// --- API implementation --------------------------------------------------

EmergencyContact _contactFromJson(Map<String, dynamic> json) => EmergencyContact(
      id: json['id'] as String,
      name: json['name'] as String,
      phone: json['phone'] as String,
      relation: json['relation'] as String? ?? '',
    );

class ApiExtrasRepository implements ExtrasRepository {
  ApiExtrasRepository(this.client);

  final ApiClient client;

  @override
  Future<FareEstimate> estimateFare({
    required double distanceKm,
    double durationMinutes = 0,
    String vehicleType = 'car',
    DateTime? at,
  }) async {
    final data = await client.post('/fares/estimate.php', body: {
      'distance_km': distanceKm,
      'duration_minutes': durationMinutes,
      'vehicle_type': vehicleType,
      if (at != null) 'at': at.toIso8601String(),
    });
    return fareEstimateFromJson(data as Map<String, dynamic>);
  }

  @override
  Future<FareRule> fareRule() async =>
      fareRuleFromJson(await client.get('/fares/rule.php') as Map<String, dynamic>);

  @override
  Future<Wallet> wallet({String? userId}) async =>
      walletFromJson(await client.get('/wallet/balance.php') as Map<String, dynamic>);

  @override
  Future<WithdrawalRequest> requestWithdrawal(
    double amount, {
    String? userId,
  }) async =>
      withdrawalFromJson(await client.post('/wallet/withdraw.php', body: {
        'amount': amount,
      }) as Map<String, dynamic>);

  @override
  Future<List<WithdrawalRequest>> myWithdrawals({String? userId}) async {
    final data = await client.get('/wallet/withdrawals.php') as List;
    return data
        .map((e) => withdrawalFromJson(e as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<List<WithdrawalRequest>> adminWithdrawals({
    String status = 'pending',
  }) async {
    final data = await client.get('/admin/withdrawals.php', query: {
      'status': status,
    }) as List;
    return data
        .map((e) => withdrawalFromJson(e as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<WithdrawalRequest> decideWithdrawal(
    String id, {
    required bool approve,
    String? note,
  }) async =>
      withdrawalFromJson(await client.post('/admin/withdrawals.php', body: {
        'id': id,
        'action': approve ? 'approve' : 'reject',
        if (note != null && note.isNotEmpty) 'note': note,
      }) as Map<String, dynamic>);

  @override
  Future<Payment> pay({
    String? rideStatusId,
    String? payeeId,
    required double amount,
    PaymentMethod method = PaymentMethod.cash,
    String? userId,
  }) async {
    final data = await client.post('/payments/create.php', body: {
      if (rideStatusId != null) 'ride_status_id': rideStatusId,
      if (payeeId != null) 'payee_id': payeeId,
      'amount': amount,
      'method': method.name,
    });
    return paymentFromJson(data as Map<String, dynamic>);
  }

  @override
  Future<List<Payment>> myPayments({String? userId}) async {
    final data = await client.get('/payments/mine.php') as List;
    return data
        .map((e) => paymentFromJson(e as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<DriverProfile> driverProfile({String? userId}) async =>
      driverFromJson(await client.get('/driver/me.php') as Map<String, dynamic>);

  @override
  Future<DriverProfile> applyDriver({
    required String vehicleType,
    required String vehicleModel,
    required String licenseNumber,
    String? idDocumentUrl,
    String? licenseDocumentUrl,
    String? userId,
  }) async {
    final data = await client.post('/driver/apply.php', body: {
      'vehicle_type': vehicleType,
      'vehicle_model': vehicleModel,
      'license_number': licenseNumber,
      if (idDocumentUrl != null) 'id_document_url': idDocumentUrl,
      if (licenseDocumentUrl != null)
        'license_document_url': licenseDocumentUrl,
    });
    return driverFromJson(data as Map<String, dynamic>);
  }

  @override
  Future<Earnings> earnings({String? userId}) async =>
      earningsFromJson(await client.get('/driver/earnings.php') as Map<String, dynamic>);

  @override
  Future<SosEvent> raiseSos({
    String? rideStatusId,
    String message = '',
    String? userId,
  }) async {
    final data = await client.post('/sos/create.php', body: {
      if (rideStatusId != null) 'ride_status_id': rideStatusId,
      'message': message,
    });
    return sosFromJson(data as Map<String, dynamic>);
  }

  @override
  Future<List<SosEvent>> mySos({String? userId}) async {
    final data = await client.get('/sos/mine.php') as List;
    return data.map((e) => sosFromJson(e as Map<String, dynamic>)).toList();
  }

  @override
  Future<void> resolveSos(String id, {String? userId}) async {
    await client.post('/sos/resolve.php?id=$id');
  }

  @override
  Future<List<SosEvent>> rideSos(String rideStatusId) async {
    final data = await client.get(
      '/sos/ride.php',
      query: {'ride_status_id': rideStatusId},
    ) as List;
    return data.map((e) => sosFromJson(e as Map<String, dynamic>)).toList();
  }

  @override
  Future<List<EmergencyContact>> emergencyContacts() async {
    final data = await client.get('/contacts/list.php') as List;
    return data
        .map((e) => _contactFromJson(e as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<EmergencyContact> addEmergencyContact({
    required String name,
    required String phone,
    String relation = '',
  }) async {
    final data = await client.post(
      '/contacts/create.php',
      body: {'name': name, 'phone': phone, 'relation': relation},
    ) as Map<String, dynamic>;
    return _contactFromJson(data);
  }

  @override
  Future<void> removeEmergencyContact(String id) async {
    await client.delete('/contacts/delete.php?id=$id');
  }

  @override
  Future<SosEvent> sosShare(String shareToken) async => sosShareFromJson(
        await client.get('/sos/share.php', query: {'token': shareToken})
            as Map<String, dynamic>,
      );

  @override
  Future<String?> uploadAvatar(
    String filePath, {
    void Function(double progress)? onProgress,
  }) =>
      _upload(filePath, 'avatar', onProgress: onProgress);

  @override
  Future<String?> uploadDriverDocument(
    String filePath,
    String kind, {
    void Function(double progress)? onProgress,
  }) =>
      _upload(filePath, kind, onProgress: onProgress);

  Future<String?> _upload(
    String filePath,
    String kind, {
    void Function(double progress)? onProgress,
  }) async {
    final data = await client.uploadFile(
      '/photos/upload.php',
      filePath: filePath,
      field: 'file',
      fields: {'kind': kind},
      onProgress: onProgress,
    ) as Map<String, dynamic>;
    return data['url'] as String?;
  }

  @override
  Future<List<GeoPlace>> searchPlaces(String query) async {
    final data = await client.get('/geo/search.php', query: {'q': query}) as List;
    return data
        .map((e) => GeoPlace(
              name: (e as Map<String, dynamic>)['display_name'] as String? ?? '',
              lat: (e['lat'] as num?)?.toDouble() ?? 0,
              lon: (e['lon'] as num?)?.toDouble() ?? 0,
            ))
        .toList();
  }

  @override
  Future<GeoPlace?> reverseGeocode({
    required double lat,
    required double lon,
  }) async {
    final data = await client.get(
      '/geo/reverse.php',
      query: {'lat': '$lat', 'lon': '$lon'},
    ) as Map<String, dynamic>?;
    if (data == null) return null;
    return GeoPlace(
      name: data['display_name'] as String? ?? '',
      lat: (data['lat'] as num?)?.toDouble() ?? lat,
      lon: (data['lon'] as num?)?.toDouble() ?? lon,
    );
  }

  @override
  Future<void> updateTracking({
    required String rideStatusId,
    required double lat,
    required double lng,
  }) async {
    await client.post('/tracking/update.php', body: {
      'ride_status_id': rideStatusId,
      'lat': lat,
      'lng': lng,
    });
  }

  @override
  Future<List<TrackedPosition>> getTracking(String rideStatusId) async {
    final data = await client.get(
      '/tracking/get.php',
      query: {'ride_status_id': rideStatusId},
    ) as List;
    return data.map((e) {
      final m = e as Map<String, dynamic>;
      return TrackedPosition(
        userId: m['user_id'] as String,
        name: m['name'] as String? ?? 'Traveller',
        lat: (m['lat'] as num).toDouble(),
        lng: (m['lng'] as num).toDouble(),
        updatedAt: DateTime.parse(m['updated_at'] as String),
        trail: (m['trail'] as List?)
                ?.map((p) {
                  final point = p as Map<String, dynamic>;
                  return TrailPoint(
                    lat: (point['lat'] as num).toDouble(),
                    lng: (point['lng'] as num).toDouble(),
                    at: DateTime.tryParse(
                          (point['at'] as String? ?? '')
                              .replaceFirst(' ', 'T'),
                        ) ??
                        DateTime.now(),
                  );
                })
                .toList() ??
            const [],
      );
    }).toList();
  }

  @override
  Future<AdminStats> adminStats() async =>
      adminStatsFromJson(await client.get('/admin/stats.php') as Map<String, dynamic>);

  @override
  Future<List<AppUser>> adminUsers({String? query}) async {
    final data = await client.get('/admin/users.php', query: {
      if (query != null && query.isNotEmpty) 'query': query,
    }) as List;
    return data.map((e) => userFromJson(e as Map<String, dynamic>)).toList();
  }

  @override
  Future<AppUser> adminUpdateUser(
    String id, {
    UserRole? role,
    bool? isSuspended,
    bool? isDriverVerified,
    DriverStatus? driverStatus,
    double? walletBalance,
    double? walletDelta,
  }) async {
    final data = await client.patch('/admin/users.php', body: {
      'id': id,
      if (role != null) 'role': role.name,
      if (isSuspended != null) 'is_suspended': isSuspended,
      if (isDriverVerified != null) 'is_driver_verified': isDriverVerified,
      if (driverStatus != null) 'driver_status': driverStatus.name,
      if (walletBalance != null) 'wallet_balance': walletBalance,
      if (walletDelta != null) 'wallet_delta': walletDelta,
    });
    return userFromJson(data as Map<String, dynamic>);
  }

  @override
  Future<List<AppUser>> adminDrivers({String status = 'pending'}) async {
    final data =
        await client.get('/admin/drivers.php', query: {'status': status}) as List;
    return data.map((e) => userFromJson(e as Map<String, dynamic>)).toList();
  }

  @override
  Future<List<RideStatus>> adminRides({String status = 'active'}) async {
    final data =
        await client.get('/admin/rides.php', query: {'status': status}) as List;
    return data
        .map((e) => statusFromJson(e as Map<String, dynamic>).status)
        .toList();
  }

  @override
  Future<void> adminCancelRide(String id) async {
    await client.post('/admin/rides.php', body: {'id': id});
  }

  @override
  Future<List<Report>> adminReports({String status = 'open'}) async {
    final data =
        await client.get('/admin/reports.php', query: {'status': status}) as List;
    return data.map((e) => reportFromJson(e as Map<String, dynamic>)).toList();
  }

  @override
  Future<void> adminResolveReport(
    String id, {
    String status = 'resolved',
    String note = '',
  }) async {
    await client.post('/admin/reports.php', body: {
      'id': id,
      'status': status,
      'admin_note': note,
    });
  }

  @override
  Future<List<SosEvent>> adminSos({String status = 'all'}) async {
    final data = await client.get('/admin/sos.php', query: {'status': status}) as List;
    return data.map((e) => sosFromJson(e as Map<String, dynamic>)).toList();
  }

  @override
  Future<void> adminResolveSos(String id) async {
    await client.post('/admin/sos.php', body: {'id': id});
  }

  @override
  Future<List<Payment>> adminPayments() async {
    final data = await client.get('/admin/payments.php') as List;
    return data.map((e) => paymentFromJson(e as Map<String, dynamic>)).toList();
  }

  @override
  Future<FareRule> adminFares() async =>
      fareRuleFromJson(await client.get('/admin/fares.php') as Map<String, dynamic>);

  @override
  Future<FareRule> adminUpdateFares(FareRule rule) async {
    final data = await client.put('/admin/fares.php', body: {
      'base_fare': rule.baseFare,
      'per_km': rule.perKm,
      'per_minute': rule.perMinute,
      'minimum_fare': rule.minimumFare,
      'car_multiplier': rule.carMultiplier,
      'bike_multiplier': rule.bikeMultiplier,
      'van_multiplier': rule.vanMultiplier,
      'peak_multiplier': rule.peakMultiplier,
      'night_multiplier': rule.nightMultiplier,
      'night_start_hour': rule.nightStartHour,
      'night_end_hour': rule.nightEndHour,
      'commission_percent': rule.commissionPercent,
    });
    return fareRuleFromJson(data as Map<String, dynamic>);
  }
}
