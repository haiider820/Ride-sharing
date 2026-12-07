// CO-Ride data models. Field names follow the spec exactly.
// No model ever carries a secret; phone numbers are masked at the
// repository boundary (see security.dart) and only revealed to the two
// parties of an accepted request.

enum GenderPreference { any, womenOnly, menOnly }

extension GenderPreferenceLabel on GenderPreference {
  String get label => switch (this) {
        GenderPreference.any => 'Anyone',
        GenderPreference.womenOnly => 'Women only',
        GenderPreference.menOnly => 'Men only',
      };
}

/// What kind of post a status is. Today every status is a ride share;
/// the field exists so later post types can coexist without assuming
/// every status is a companion request.
enum PostType { rideShare }

extension PostTypeLabel on PostType {
  String get label => switch (this) {
        PostType.rideShare => 'Ride Share',
      };
}

/// Size categories for a package. Weight is capped at 30 kg (see
/// SECURITY.md — a car boot, not a courier van).
enum PackageSize { s, m, l }

extension PackageSizeLabel on PackageSize {
  String get label => switch (this) {
        PackageSize.s => 'S — up to 5 kg',
        PackageSize.m => 'M — up to 15 kg',
        PackageSize.l => 'L — up to 30 kg',
      };
}

/// What a join request is for: travelling as a companion, or sending a
/// package on someone else's ride.
enum RequestType { companion, package }

extension RequestTypeLabel on RequestType {
  String get label => switch (this) {
        RequestType.companion => 'Companion',
        RequestType.package => 'Package',
      };
}

enum RideStatusState { active, matched, full, expired, cancelled }

extension RideStatusStateLabel on RideStatusState {
  String get label => switch (this) {
        RideStatusState.active => 'Active',
        RideStatusState.matched => 'Matched',
        RideStatusState.full => 'Full',
        RideStatusState.expired => 'Expired',
        RideStatusState.cancelled => 'Cancelled',
      };
}

enum RequestState { pending, accepted, declined, cancelled }

class AppUser {
  const AppUser({
    required this.id,
    required this.name,
    required this.phone,
    this.email,
    this.photoUrl,
    this.city,
    this.bio,
    this.isVerified = false,
    this.isPhoneVerified = false,
    this.rating = 0,
    this.ratingCount = 0,
    this.tripCount = 0,
    required this.createdAt,
  });

  final String id;
  final String name;

  /// Full phone — never rendered in the feed; masked via [maskPhone]
  /// everywhere except a chat between accepted parties.
  final String phone;
  final String? email;
  final String? photoUrl;

  /// Home city (optional — shown on the profile, not a gating field).
  final String? city;
  final String? bio;
  final bool isVerified;

  /// True once the OTP flow has verified this phone number. Set by the
  /// auth repository on successful OTP verification.
  final bool isPhoneVerified;

  /// Average rating (0 when unrated). Never invented: starts at 0 and
  /// only changes through real reviews.
  final double rating;
  final int ratingCount;
  final int tripCount;
  final DateTime createdAt;

  /// PROFILE GATE — computed from the required fields being non-null:
  /// a real name (not the 'Traveller' placeholder assigned at first OTP
  /// sign-in), a photo, and a phone-verified account. Posting a status
  /// and requesting to join are locked until this is true — enforced in
  /// the repository AND on the FastAPI server, not just in the UI. The feed
  /// stays readable before that (read-only preview).
  bool get isProfileComplete =>
      name.trim().length >= 2 &&
      name.trim().toLowerCase() != 'traveller' &&
      (photoUrl ?? '').trim().isNotEmpty &&
      isPhoneVerified;

  AppUser copyWith({
    String? name,
    String? photoUrl,
    String? city,
    String? bio,
    bool? isVerified,
    bool? isPhoneVerified,
    double? rating,
    int? ratingCount,
    int? tripCount,
  }) =>
      AppUser(
        id: id,
        name: name ?? this.name,
        phone: phone,
        email: email,
        photoUrl: photoUrl ?? this.photoUrl,
        city: city ?? this.city,
        bio: bio ?? this.bio,
        isVerified: isVerified ?? this.isVerified,
        isPhoneVerified: isPhoneVerified ?? this.isPhoneVerified,
        rating: rating ?? this.rating,
        ratingCount: ratingCount ?? this.ratingCount,
        tripCount: tripCount ?? this.tripCount,
        createdAt: createdAt,
      );
}

class RideStatus {
  const RideStatus({
    required this.id,
    required this.userId,
    required this.originText,
    this.originLat,
    this.originLng,
    required this.destinationText,
    this.destinationLat,
    this.destinationLng,
    required this.departureTime,
    this.notes = '',
    this.companionLimit = 1,
    this.companionsAccepted = 0,
    this.genderPreference = GenderPreference.any,
    this.hasVehicle = false,
    this.vehicleDetails,
    this.fareSplit = false,
    this.postType = PostType.rideShare,
    this.tags = const [],
    this.acceptsPackage = false,
    this.packageTerms = '',
    this.state = RideStatusState.active,
    required this.createdAt,
  });

  final String id;
  final String userId;

  /// General area / landmark only — never an exact home address.
  final String originText;

  /// Coarse geo only (rounded to ~1 km, see security.dart). Exact pickup
  /// is agreed in chat after a request is accepted, never stored here.
  final double? originLat;
  final double? originLng;
  final String destinationText;
  final double? destinationLat;
  final double? destinationLng;
  final DateTime departureTime;
  final String notes;
  final int companionLimit;
  final int companionsAccepted;
  final GenderPreference genderPreference;
  final bool hasVehicle;
  final String? vehicleDetails;
  final bool fareSplit;

  /// Post type (today: always rideShare) + free-form tags for later
  /// post types and filtering.
  final PostType postType;
  final List<String> tags;

  /// Simplest package model: the poster says whether they are also
  /// willing to carry a package, and on what terms (short note shown on
  /// the Post Status screen). A package request is a RideRequest with
  /// requestType == package — same accept/decline/chat flow.
  final bool acceptsPackage;
  final String packageTerms;

  final RideStatusState state;
  final DateTime createdAt;

  int get spotsLeft => companionLimit - companionsAccepted;

  bool get isFull => spotsLeft <= 0;

  /// A status is live only while it is active and its departure has not
  /// passed. Expiry is derived, never trusted from a stored flag alone.
  bool get isLive =>
      state == RideStatusState.active && !isExpiredAt(DateTime.now());

  bool isExpiredAt(DateTime now) => departureTime.isBefore(now);

  /// Effective state at [now]: active statuses whose departure passed
  /// read as expired, so the feed can never show a stale trip.
  RideStatusState effectiveStateAt(DateTime now) {
    if (state == RideStatusState.active && isExpiredAt(now)) {
      return RideStatusState.expired;
    }
    if (state == RideStatusState.active && isFull) return RideStatusState.full;
    if (state == RideStatusState.matched && isFull) return RideStatusState.full;
    return state;
  }

  RideStatus copyWith({
    String? originText,
    String? destinationText,
    DateTime? departureTime,
    String? notes,
    int? companionLimit,
    int? companionsAccepted,
    GenderPreference? genderPreference,
    bool? hasVehicle,
    String? vehicleDetails,
    bool? fareSplit,
    PostType? postType,
    List<String>? tags,
    bool? acceptsPackage,
    String? packageTerms,
    RideStatusState? state,
  }) =>
      RideStatus(
        id: id,
        userId: userId,
        originText: originText ?? this.originText,
        originLat: originLat,
        originLng: originLng,
        destinationText: destinationText ?? this.destinationText,
        destinationLat: destinationLat,
        destinationLng: destinationLng,
        departureTime: departureTime ?? this.departureTime,
        notes: notes ?? this.notes,
        companionLimit: companionLimit ?? this.companionLimit,
        companionsAccepted: companionsAccepted ?? this.companionsAccepted,
        genderPreference: genderPreference ?? this.genderPreference,
        hasVehicle: hasVehicle ?? this.hasVehicle,
        vehicleDetails: vehicleDetails ?? this.vehicleDetails,
        fareSplit: fareSplit ?? this.fareSplit,
        postType: postType ?? this.postType,
        tags: tags ?? this.tags,
        acceptsPackage: acceptsPackage ?? this.acceptsPackage,
        packageTerms: packageTerms ?? this.packageTerms,
        state: state ?? this.state,
        createdAt: createdAt,
      );
}

class RideRequest {
  const RideRequest({
    required this.id,
    required this.rideStatusId,
    required this.requesterId,
    this.message = '',
    this.status = RequestState.pending,
    this.requestType = RequestType.companion,
    this.packageDescription,
    this.packageSize,
    this.packageWeightKg,
    this.dropOffContact,
    required this.createdAt,
  });

  final String id;
  final String rideStatusId;
  final String requesterId;
  final String message;
  final RequestState status;

  /// Companion or package. Package requests carry the conditional
  /// fields below; companion requests leave them null.
  final RequestType requestType;

  /// What the package is, in plain words (contents must be declared —
  /// no cash, no valuables, no illegal/prohibited items).
  final String? packageDescription;

  /// Approximate size/weight of the package (max 30 kg).
  final PackageSize? packageSize;
  final double? packageWeightKg;

  /// Who receives the package at the other end, if the sender is not
  /// the requester. Only shown to the poster and, after acceptance,
  /// in chat.
  final String? dropOffContact;

  final DateTime createdAt;

  RideRequest copyWith({RequestState? status}) => RideRequest(
        id: id,
        rideStatusId: rideStatusId,
        requesterId: requesterId,
        message: message,
        status: status ?? this.status,
        requestType: requestType,
        packageDescription: packageDescription,
        packageSize: packageSize,
        packageWeightKg: packageWeightKg,
        dropOffContact: dropOffContact,
        createdAt: createdAt,
      );
}

class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.senderId,
    required this.text,
    required this.timestamp,
  });

  final String id;
  final String senderId;

  /// Plain text only — rendered as text, never as HTML.
  final String text;
  final DateTime timestamp;
}

class ChatThread {
  const ChatThread({
    required this.id,
    required this.rideStatusId,
    required this.participantIds,
    this.messages = const [],
  });

  final String id;
  final String rideStatusId;
  final List<String> participantIds;
  final List<ChatMessage> messages;

  ChatMessage? get lastMessage => messages.isEmpty ? null : messages.last;
}

class Review {
  const Review({
    required this.id,
    required this.rideStatusId,
    required this.fromUserId,
    required this.toUserId,
    required this.rating,
    this.comment = '',
    required this.createdAt,
  });

  final String id;
  final String rideStatusId;
  final String fromUserId;
  final String toUserId;
  final int rating; // 1–5
  final String comment;
  final DateTime createdAt;
}

enum ReportReason { harassment, noShow, unsafeBehaviour, spam, fakeProfile, other }

extension ReportReasonLabel on ReportReason {
  String get label => switch (this) {
        ReportReason.harassment => 'Harassment',
        ReportReason.noShow => 'No-show',
        ReportReason.unsafeBehaviour => 'Unsafe behaviour',
        ReportReason.spam => 'Spam',
        ReportReason.fakeProfile => 'Fake profile',
        ReportReason.other => 'Something else',
      };
}

class Report {
  const Report({
    required this.id,
    required this.reporterId,
    required this.reportedUserId,
    this.rideStatusId,
    required this.reason,
    this.details = '',
    required this.createdAt,
  });

  final String id;
  final String reporterId;
  final String reportedUserId;
  final String? rideStatusId;
  final ReportReason reason;
  final String details;
  final DateTime createdAt;
}
