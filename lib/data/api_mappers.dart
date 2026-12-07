import '../models/models.dart';

/// JSON <-> model mapping for the FastAPI backend. The demo repository
/// never touches this file; the API repositories use it for every call.

AppUser userFromJson(Map<String, dynamic> json) => AppUser(
      id: json['id'] as String,
      name: json['name'] as String? ?? 'Traveller',
      phone: json['phone'] as String? ?? '',
      photoUrl: json['photo_url'] as String?,
      city: json['city'] as String?,
      bio: json['bio'] as String?,
      isVerified: json['is_verified'] as bool? ?? false,
      isPhoneVerified: json['is_phone_verified'] as bool? ?? false,
      rating: (json['rating'] as num?)?.toDouble() ?? 0,
      ratingCount: json['rating_count'] as int? ?? 0,
      tripCount: json['trip_count'] as int? ?? 0,
      createdAt: DateTime.parse(json['created_at'] as String),
    );

({RideStatus status, AppUser? poster}) statusFromJson(Map<String, dynamic> json) {
  final poster = json['poster'] as Map<String, dynamic>?;
  return (
    status: RideStatus(
      id: json['id'] as String,
      userId: json['user_id'] as String,
      originText: json['origin_text'] as String,
      destinationText: json['destination_text'] as String,
      departureTime: DateTime.parse(json['departure_time'] as String),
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
    );

Map<String, dynamic> statusToJson(RideStatus status) => {
      'origin_text': status.originText,
      'destination_text': status.destinationText,
      'departure_time': status.departureTime.toIso8601String(),
      'notes': status.notes,
      'companion_limit': status.companionLimit,
      'gender_preference': status.genderPreference.name,
      'has_vehicle': status.hasVehicle,
      'vehicle_details': status.vehicleDetails,
      'fare_split': status.fareSplit,
      'accepts_package': status.acceptsPackage,
      'package_terms': status.packageTerms,
      'tags': status.tags,
    };

Map<String, dynamic> requestToJson({
  required String message,
  required RequestType requestType,
  String? packageDescription,
  PackageSize? packageSize,
  double? packageWeightKg,
  String? dropOffContact,
  bool contentsDeclared = false,
}) =>
    {
      'message': message,
      'request_type': requestType.name,
      if (packageDescription != null) 'package_description': packageDescription,
      if (packageSize != null) 'package_size': packageSize.name,
      if (packageWeightKg != null) 'package_weight': packageWeightKg,
      if (dropOffContact != null) 'dropoff_contact': dropOffContact,
      'contents_declared': contentsDeclared,
    };
