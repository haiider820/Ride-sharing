import '../models/models.dart';

/// JSON <-> model mapping for the CO-Ride API. The demo repository
/// never touches this file; the API repositories use it for every call.

AppUser userFromJson(Map<String, dynamic> json) => AppUser(
      id: json['id'] as String,
      name: json['name'] as String? ?? 'Traveller',
      phone: json['phone'] as String? ?? '',
      email: json['email'] as String?,
      photoUrl: json['photo_url'] as String?,
      city: json['city'] as String?,
      bio: json['bio'] as String?,
      gender: json['gender'] as String?,
      isVerified: json['is_verified'] as bool? ?? false,
      rating: (json['rating'] as num?)?.toDouble() ?? 0,
      ratingCount: json['rating_count'] as int? ?? 0,
      tripCount: json['trip_count'] as int? ?? 0,
      role: json['role'] == 'admin' ? UserRole.admin : UserRole.user,
      isSuspended: json['is_suspended'] as bool? ?? false,
      isDriverVerified: json['is_driver_verified'] as bool? ?? false,
      driverStatus: DriverStatus.values.firstWhere(
        (s) => s.name == json['driver_status'],
        orElse: () => DriverStatus.none,
      ),
      lateCancels: json['late_cancels'] as int? ?? 0,
      vehicleType: json['vehicle_type'] as String? ?? 'car',
      vehicleModel: json['vehicle_model'] as String?,
      licenseNumber: json['license_number'] as String?,
      idDocumentUrl: json['id_document_url'] as String?,
      licenseDocumentUrl: json['license_document_url'] as String?,
      walletBalance: (json['wallet_balance'] as num?)?.toDouble() ?? 0,
      createdAt: DateTime.parse(json['created_at'] as String),
    );

({RideStatus status, AppUser? poster}) statusFromJson(Map<String, dynamic> json) {
  final poster = json['poster'] as Map<String, dynamic>?;
  return (
    status: RideStatus(
      id: json['id'] as String,
      userId: json['user_id'] as String,
      originText: json['origin_text'] as String,
      originLat: (json['origin_lat'] as num?)?.toDouble(),
      originLng: (json['origin_lng'] as num?)?.toDouble(),
      destinationText: json['destination_text'] as String,
      destinationLat: (json['destination_lat'] as num?)?.toDouble(),
      destinationLng: (json['destination_lng'] as num?)?.toDouble(),
      departureTime: DateTime.parse(json['departure_time'] as String),
      returnTime: json['return_time'] == null
          ? null
          : DateTime.tryParse(json['return_time'] as String),
      tripType: TripType.fromApi(json['trip_type'] as String?),
      notes: json['notes'] as String? ?? '',
      companionLimit: json['companion_limit'] as int? ?? 1,
      companionsAccepted: json['companions_accepted'] as int? ?? 0,
      genderPreference: GenderPreference.values.firstWhere(
        (g) => g.name == json['gender_preference'],
        orElse: () => GenderPreference.any,
      ),
      hasVehicle: json['has_vehicle'] as bool? ?? false,
      vehicleDetails: json['vehicle_details'] as String?,
      fareSplit: json['fare_split'] as bool? ?? false,
      acceptsPackage: json['accepts_package'] as bool? ?? false,
      packageTerms: json['package_terms'] as String? ?? '',
      postType: PostType.rideShare,
      tags: (json['tags'] as List?)?.map((t) => t.toString()).toList() ?? const [],
      state: RideStatusState.values.firstWhere(
        (s) => s.name == json['status'],
        orElse: () => RideStatusState.active,
      ),
      distanceKm: (json['distance_km'] as num?)?.toDouble(),
      vehicleType: json['vehicle_type'] as String? ?? 'car',
      estimatedFare: (json['estimated_fare'] as num?)?.toDouble(),
      askedFare: (json['asked_fare'] as num?)?.toDouble(),
      surgeMultiplier: (json['surge_multiplier'] as num?)?.toDouble() ?? 1.0,
      createdAt: DateTime.parse(json['created_at'] as String),
    ),
    poster: poster == null ? null : userFromJson(poster),
  );
}

({RideRequest request, AppUser? requester}) requestFromJson(Map<String, dynamic> json) {
  final requester = json['requester'] as Map<String, dynamic>?;
  return (
    request: RideRequest(
      id: json['id'] as String,
      rideStatusId: json['ride_status_id'] as String,
      requesterId: json['requester_id'] as String,
      message: json['message'] as String? ?? '',
      status: RequestState.values.firstWhere(
        (s) => s.name == json['status'],
        orElse: () => RequestState.pending,
      ),
      requestType: RequestType.values.firstWhere(
        (t) => t.name == json['request_type'],
        orElse: () => RequestType.companion,
      ),
      packageDescription: json['package_description'] as String?,
      packageSize: json['package_size'] == null
          ? null
          : PackageSize.values.firstWhere(
              (s) => s.name == json['package_size'],
              orElse: () => PackageSize.m,
            ),
      packageWeightKg: (json['package_weight'] as num?)?.toDouble(),
      dropOffContact: json['dropoff_contact'] as String?,
      offerFare: (json['offer_fare'] as num?)?.toDouble(),
      seats: (json['seats'] as num?)?.toInt() ?? 1,
      expiresAt: json['expires_at'] == null
          ? null
          : DateTime.parse(json['expires_at'] as String),
      cancelReason: json['cancel_reason'] as String?,
      rideState: RideStatusState.values.firstWhere(
        (s) =>
            s.name ==
            ((json['ride_status'] as Map<String, dynamic>?)?['status'] ??
                'active'),
        orElse: () => RideStatusState.active,
      ),
      createdAt: DateTime.parse(json['created_at'] as String),
    ),
    requester: requester == null ? null : userFromJson(requester),
  );
}

ChatMessage messageFromJson(Map<String, dynamic> json) => ChatMessage(
      id: json['id'] as String,
      senderId: json['sender_id'] as String,
      text: json['text'] as String,
      timestamp: DateTime.parse(json['created_at'] as String),
    );

Review reviewFromJson(Map<String, dynamic> json) => Review(
      id: json['id'] as String,
      rideStatusId: json['ride_status_id'] as String,
      fromUserId: json['from_user_id'] as String,
      toUserId: json['to_user_id'] as String,
      rating: json['rating'] as int,
      comment: json['comment'] as String? ?? '',
      createdAt: DateTime.parse(json['created_at'] as String),
      reviewer: json['reviewer'] == null
          ? null
          : userFromJson(json['reviewer'] as Map<String, dynamic>),
    );

Map<String, dynamic> statusToJson(RideStatus status) => {
      'origin_text': status.originText,
      if (status.originLat != null) 'origin_lat': status.originLat,
      if (status.originLng != null) 'origin_lng': status.originLng,
      'destination_text': status.destinationText,
      if (status.destinationLat != null) 'destination_lat': status.destinationLat,
      if (status.destinationLng != null) 'destination_lng': status.destinationLng,
      'departure_time': status.departureTime.toIso8601String(),
      'trip_type': status.tripType.apiName,
      if (status.returnTime != null)
        'return_time': status.returnTime!.toIso8601String(),
      'notes': status.notes,
      'companion_limit': status.companionLimit,
      'gender_preference': status.genderPreference.name,
      'has_vehicle': status.hasVehicle,
      'vehicle_details': status.vehicleDetails,
      'fare_split': status.fareSplit,
      'accepts_package': status.acceptsPackage,
      'package_terms': status.packageTerms,
      'tags': status.tags,
      if (status.distanceKm != null) 'distance_km': status.distanceKm,
      'vehicle_type': status.vehicleType,
      if (status.askedFare != null) 'asked_fare': status.askedFare,
    };

Map<String, dynamic> requestToJson({
  required String message,
  required RequestType requestType,
  String? packageDescription,
  PackageSize? packageSize,
  double? packageWeightKg,
  String? dropOffContact,
  double? offerFare,
  int seats = 1,
  bool contentsDeclared = false,
}) =>
    {
      'message': message,
      'request_type': requestType.name,
      if (packageDescription != null) 'package_description': packageDescription,
      if (packageSize != null) 'package_size': packageSize.name,
      if (packageWeightKg != null) 'package_weight': packageWeightKg,
      if (dropOffContact != null) 'dropoff_contact': dropOffContact,
      if (offerFare != null) 'offer_fare': offerFare,
      if (requestType == RequestType.companion) 'seats': seats,
      'contents_declared': contentsDeclared,
    };

PaymentMethod _method(String? name) => PaymentMethod.values.firstWhere(
      (m) => m.name == name,
      orElse: () => PaymentMethod.cash,
    );

FareEstimate fareEstimateFromJson(Map<String, dynamic> json) => FareEstimate(
      distanceKm: (json['distance_km'] as num?)?.toDouble() ?? 0,
      vehicleType: json['vehicle_type'] as String? ?? 'car',
      baseFare: (json['base_fare'] as num?)?.toDouble() ?? 0,
      perKm: (json['per_km'] as num?)?.toDouble() ?? 0,
      perMinute: (json['per_minute'] as num?)?.toDouble() ?? 0,
      surgeMultiplier: (json['surge_multiplier'] as num?)?.toDouble() ?? 1,
      vehicleMultiplier: (json['vehicle_multiplier'] as num?)?.toDouble() ?? 1,
      estimatedFare: (json['estimated_fare'] as num?)?.toDouble() ?? 0,
      minimumFare: (json['minimum_fare'] as num?)?.toDouble() ?? 0,
      commission: (json['commission'] as num?)?.toDouble() ?? 0,
      currency: json['currency'] as String? ?? 'PKR',
    );

Payment paymentFromJson(Map<String, dynamic> json) => Payment(
      id: json['id'] as String,
      rideStatusId: json['ride_status_id'] as String?,
      payerId: json['payer_id'] as String,
      payeeId: json['payee_id'] as String?,
      amount: (json['amount'] as num?)?.toDouble() ?? 0,
      commission: (json['commission'] as num?)?.toDouble() ?? 0,
      method: _method(json['method'] as String?),
      status: json['status'] as String? ?? 'paid',
      reference: json['reference'] as String? ?? '',
      createdAt: DateTime.parse(json['created_at'] as String),
    );

Wallet walletFromJson(Map<String, dynamic> json) => Wallet(
      balance: (json['balance'] as num?)?.toDouble() ?? 0,
      currency: json['currency'] as String? ?? 'PKR',
      commissionDue: (json['commission_due'] as num?)?.toDouble() ?? 0,
      payments: (json['payments'] as List?)
              ?.map((e) => paymentFromJson(e as Map<String, dynamic>))
              .toList() ??
          const [],
    );

WithdrawalRequest withdrawalFromJson(Map<String, dynamic> json) =>
    WithdrawalRequest(
      id: json['id'] as String,
      userId: json['user_id'] as String,
      userName: json['user_name'] as String?,
      userEmail: json['user_email'] as String?,
      amount: (json['amount'] as num?)?.toDouble() ?? 0,
      status: json['status'] as String? ?? 'pending',
      note: json['note'] as String?,
      createdAt: DateTime.parse(json['created_at'] as String),
      decidedAt: json['decided_at'] == null
          ? null
          : DateTime.tryParse(json['decided_at'] as String),
    );

DriverProfile driverFromJson(Map<String, dynamic> json) => DriverProfile(
      driverStatus: DriverStatus.values.firstWhere(
        (s) => s.name == json['driver_status'],
        orElse: () => DriverStatus.none,
      ),
      isDriverVerified: json['is_driver_verified'] as bool? ?? false,
      vehicleType: json['vehicle_type'] as String? ?? 'car',
      vehicleModel: json['vehicle_model'] as String?,
      licenseNumber: json['license_number'] as String?,
      idDocumentUrl: json['id_document_url'] as String?,
      licenseDocumentUrl: json['license_document_url'] as String?,
      earningsToday: (json['earnings_today'] as num?)?.toDouble() ?? 0,
      earningsWeek: (json['earnings_week'] as num?)?.toDouble() ?? 0,
      tripsCompleted: json['trips_completed'] as int? ?? 0,
      commissionPaid: (json['commission_paid'] as num?)?.toDouble() ?? 0,
    );

Earnings earningsFromJson(Map<String, dynamic> json) => Earnings(
      today: (json['today'] as num?)?.toDouble() ?? 0,
      week: (json['week'] as num?)?.toDouble() ?? 0,
      total: (json['total'] as num?)?.toDouble() ?? 0,
      tripsCompleted: json['trips_completed'] as int? ?? 0,
      commissionPaid: (json['commission_paid'] as num?)?.toDouble() ?? 0,
      currency: json['currency'] as String? ?? 'PKR',
      recent: (json['recent'] as List?)
              ?.map((e) => paymentFromJson(e as Map<String, dynamic>))
              .toList() ??
          const [],
    );

SosEvent sosFromJson(Map<String, dynamic> json) => SosEvent(
      id: json['id'] as String,
      userId: json['user_id'] as String,
      rideStatusId: json['ride_status_id'] as String?,
      message: json['message'] as String? ?? '',
      shareToken: json['share_token'] as String,
      status: json['status'] as String? ?? 'open',
      createdAt: DateTime.parse(json['created_at'] as String),
      userName: json['user_name'] as String?,
      lastLat: (json['last_lat'] as num?)?.toDouble(),
      lastLng: (json['last_lng'] as num?)?.toDouble(),
    );

/// The public share view of an SOS trip (no account fields).
SosEvent sosShareFromJson(Map<String, dynamic> json) => SosEvent(
      id: '',
      userId: '',
      shareToken: json['share_token'] as String? ?? '',
      status: json['status'] as String? ?? 'open',
      createdAt: DateTime.tryParse(
            (json['updated_at'] as String? ?? '').replaceFirst(' ', 'T'),
          ) ??
          DateTime.now(),
      userName: json['user_name'] as String?,
      lastLat: (json['last_lat'] as num?)?.toDouble(),
      lastLng: (json['last_lng'] as num?)?.toDouble(),
    );

Report reportFromJson(Map<String, dynamic> json) => Report(
      id: json['id'] as String,
      reporterId: json['reporter_id'] as String,
      reportedUserId: json['reported_user_id'] as String,
      rideStatusId: json['ride_status_id'] as String?,
      reason: ReportReason.values.firstWhere(
        (r) => r.name == json['reason'],
        orElse: () => ReportReason.other,
      ),
      details: json['details'] as String? ?? '',
      status: json['status'] as String? ?? 'open',
      adminNote: json['admin_note'] as String? ?? '',
      createdAt: DateTime.parse(json['created_at'] as String),
    );

AdminStats adminStatsFromJson(Map<String, dynamic> json) => AdminStats(
      users: json['users'] as int? ?? 0,
      drivers: json['drivers'] as int? ?? 0,
      pendingDrivers: json['pending_drivers'] as int? ?? 0,
      suspended: json['suspended'] as int? ?? 0,
      activeRides: json['active_rides'] as int? ?? 0,
      openReports: json['open_reports'] as int? ?? 0,
      openSos: json['open_sos'] as int? ?? 0,
      paymentsToday: (json['payments_today'] as num?)?.toDouble() ?? 0,
      revenueTotal: (json['revenue_total'] as num?)?.toDouble() ?? 0,
    );

FareRule fareRuleFromJson(Map<String, dynamic> json) => FareRule(
      baseFare: (json['base_fare'] as num?)?.toDouble() ?? 0,
      perKm: (json['per_km'] as num?)?.toDouble() ?? 0,
      perMinute: (json['per_minute'] as num?)?.toDouble() ?? 0,
      minimumFare: (json['minimum_fare'] as num?)?.toDouble() ?? 0,
      carMultiplier: (json['car_multiplier'] as num?)?.toDouble() ?? 1,
      bikeMultiplier: (json['bike_multiplier'] as num?)?.toDouble() ?? 1,
      vanMultiplier: (json['van_multiplier'] as num?)?.toDouble() ?? 1,
      peakMultiplier: (json['peak_multiplier'] as num?)?.toDouble() ?? 1,
      nightMultiplier: (json['night_multiplier'] as num?)?.toDouble() ?? 1,
      nightStartHour: json['night_start_hour'] as int? ?? 22,
      nightEndHour: json['night_end_hour'] as int? ?? 6,
      commissionPercent: (json['commission_percent'] as num?)?.toDouble() ?? 0,
    );
