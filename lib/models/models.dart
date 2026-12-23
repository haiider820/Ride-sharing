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

/// Size categories for a package. Weight is capped at 30 kg (a car boot,
/// not a courier van).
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

enum RideStatusState { active, matched, full, expired, cancelled, completed }

extension RideStatusStateLabel on RideStatusState {
  String get label => switch (this) {
        RideStatusState.active => 'Active',
        RideStatusState.matched => 'Matched',
        RideStatusState.full => 'Full',
        RideStatusState.expired => 'Expired',
        RideStatusState.cancelled => 'Cancelled',
        RideStatusState.completed => 'Completed',
      };

  /// Ended rides (and their chats) belong in history, not in the
  /// active lists.
  bool get isHistory =>
      this == RideStatusState.completed ||
      this == RideStatusState.cancelled ||
      this == RideStatusState.expired;
}

enum RequestState { pending, accepted, declined, cancelled, expired }

extension RequestStateLabel on RequestState {
  String get label => switch (this) {
        RequestState.pending => 'Pending',
        RequestState.accepted => 'Accepted',
        RequestState.declined => 'Declined',
        RequestState.cancelled => 'Cancelled',
        RequestState.expired => 'Expired',
      };
}

/// Account role. Admins get the in-app admin dashboard.
enum UserRole { user, admin }

/// Driver onboarding state.
enum DriverStatus { none, pending, approved, rejected }

extension DriverStatusLabel on DriverStatus {
  String get label => switch (this) {
        DriverStatus.none => 'Not a driver',
        DriverStatus.pending => 'Pending review',
        DriverStatus.approved => 'Approved',
        DriverStatus.rejected => 'Rejected',
      };
}

enum PaymentMethod { cash, wallet, card }

extension PaymentMethodLabel on PaymentMethod {
  String get label => switch (this) {
        PaymentMethod.cash => 'Cash',
        PaymentMethod.wallet => 'Wallet',
        PaymentMethod.card => 'Card',
      };
}

enum VehicleType { car, bike, van }

extension VehicleTypeLabel on VehicleType {
  String get label => switch (this) {
        VehicleType.car => 'Car',
        VehicleType.bike => 'Bike',
        VehicleType.van => 'Van',
      };
}

class AppUser {
  const AppUser({
    required this.id,
    required this.name,
    required this.phone,
    this.email,
    this.photoUrl,
    this.city,
    this.bio,
    this.gender,
    this.isVerified = false,
    this.rating = 0,
    this.ratingCount = 0,
    this.tripCount = 0,
    this.role = UserRole.user,
    this.isSuspended = false,
    this.isDriverVerified = false,
    this.driverStatus = DriverStatus.none,
    this.lateCancels = 0,
    this.vehicleType = 'car',
    this.vehicleModel,
    this.licenseNumber,
    this.idDocumentUrl,
    this.licenseDocumentUrl,
    this.walletBalance = 0,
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

  /// 'male', 'female' or 'other' (asked at sign-up); null when skipped.
  final String? gender;
  final bool isVerified;

  /// Average rating (0 when unrated). Never invented: starts at 0 and
  /// only changes through real reviews.
  final double rating;
  final int ratingCount;
  final int tripCount;

  /// Account role, driver onboarding state and wallet balance.
  final UserRole role;
  final bool isSuspended;
  final bool isDriverVerified;
  final DriverStatus driverStatus;

  /// How many times this person left an accepted ride inside the last
  /// three hours before departure. Shown to drivers before accepting.
  final int lateCancels;
  final String vehicleType;
  final String? vehicleModel;

  /// Driver verification details. Only the owner and admins receive these
  /// from the API; documents are served through an authenticated request.
  final String? licenseNumber;
  final String? idDocumentUrl;
  final String? licenseDocumentUrl;
  final double walletBalance;

  bool get isAdmin => role == UserRole.admin;

  final DateTime createdAt;

  /// PROFILE GATE — a real display name and a home city. Posting a status
  /// and requesting to join are locked until this is true — enforced in
  /// the repository AND on the API server, not just in the UI. The
  /// feed stays readable before that (read-only preview).
  bool get isProfileComplete =>
      name.trim().length >= 2 &&
      name.trim().toLowerCase() != 'traveller' &&
      (city ?? '').trim().isNotEmpty;

  AppUser copyWith({
    String? name,
    String? photoUrl,
    String? city,
    String? bio,
    String? gender,
    bool? isVerified,
    double? rating,
    int? ratingCount,
    int? tripCount,
    UserRole? role,
    bool? isSuspended,
    bool? isDriverVerified,
    DriverStatus? driverStatus,
    int? lateCancels,
    String? vehicleType,
    String? vehicleModel,
    String? licenseNumber,
    String? idDocumentUrl,
    String? licenseDocumentUrl,
    double? walletBalance,
  }) =>
      AppUser(
        id: id,
        name: name ?? this.name,
        phone: phone,
        email: email,
        photoUrl: photoUrl ?? this.photoUrl,
        city: city ?? this.city,
        bio: bio ?? this.bio,
        gender: gender ?? this.gender,
        isVerified: isVerified ?? this.isVerified,
        rating: rating ?? this.rating,
        ratingCount: ratingCount ?? this.ratingCount,
        tripCount: tripCount ?? this.tripCount,
        role: role ?? this.role,
        isSuspended: isSuspended ?? this.isSuspended,
        isDriverVerified: isDriverVerified ?? this.isDriverVerified,
        driverStatus: driverStatus ?? this.driverStatus,
        lateCancels: lateCancels ?? this.lateCancels,
        vehicleType: vehicleType ?? this.vehicleType,
        vehicleModel: vehicleModel ?? this.vehicleModel,
        licenseNumber: licenseNumber ?? this.licenseNumber,
        idDocumentUrl: idDocumentUrl ?? this.idDocumentUrl,
        licenseDocumentUrl: licenseDocumentUrl ?? this.licenseDocumentUrl,
        walletBalance: walletBalance ?? this.walletBalance,
        createdAt: createdAt,
      );
}

/// One-way or a round trip (the driver comes back).
enum TripType {
  oneWay('One-way'),
  twoWay('Round trip');

  const TripType(this.label);

  final String label;

  String get apiName => this == TripType.twoWay ? 'two_way' : 'one_way';

  static TripType fromApi(String? name) =>
      name == 'two_way' ? TripType.twoWay : TripType.oneWay;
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
    this.returnTime,
    this.tripType = TripType.oneWay,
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
    this.distanceKm,
    this.vehicleType = 'car',
    this.estimatedFare,
    this.askedFare,
    this.surgeMultiplier = 1.0,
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

  /// When the driver heads back (round trips only).
  final DateTime? returnTime;
  final TripType tripType;

  bool get isRoundTrip => tripType == TripType.twoWay;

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

  /// Fare preview attached by the server when a distance is provided.
  final double? distanceKm;
  final String vehicleType;
  final double? estimatedFare;

  /// The poster's own asking fare, when they set one (overrides the
  /// estimate for negotiation).
  final double? askedFare;
  final double surgeMultiplier;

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
    DateTime? returnTime,
    bool clearReturnTime = false,
    TripType? tripType,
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
    double? distanceKm,
    String? vehicleType,
    double? estimatedFare,
    double? askedFare,
    double? surgeMultiplier,
    double? originLat,
    double? originLng,
    double? destinationLat,
    double? destinationLng,
  }) =>
      RideStatus(
        id: id,
        userId: userId,
        originText: originText ?? this.originText,
        originLat: originLat ?? this.originLat,
        originLng: originLng ?? this.originLng,
        destinationText: destinationText ?? this.destinationText,
        destinationLat: destinationLat ?? this.destinationLat,
        destinationLng: destinationLng ?? this.destinationLng,
        departureTime: departureTime ?? this.departureTime,
        returnTime: clearReturnTime ? null : (returnTime ?? this.returnTime),
        tripType: tripType ?? this.tripType,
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
        distanceKm: distanceKm ?? this.distanceKm,
        vehicleType: vehicleType ?? this.vehicleType,
        estimatedFare: estimatedFare ?? this.estimatedFare,
        askedFare: askedFare ?? this.askedFare,
        surgeMultiplier: surgeMultiplier ?? this.surgeMultiplier,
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
    this.offerFare,
    this.seats = 1,
    this.expiresAt,
    this.cancelReason,
    this.rideState = RideStatusState.active,
    required this.createdAt,
  });

  final String id;
  final String rideStatusId;
  final String requesterId;
  final String message;
  final RequestState status;

  /// State of the ride this request belongs to: ended rides move their
  /// requests (even accepted ones) to history.
  final RideStatusState rideState;

  /// Old requests belong in history, not in the active list.
  bool get isHistory =>
      rideState.isHistory ||
      status == RequestState.declined ||
      status == RequestState.cancelled ||
      status == RequestState.expired;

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

  /// The fare the requester offered, if any.
  final double? offerFare;

  /// How many seats this booking takes (1 for packages).
  final int seats;

  /// Smart-request timer and, if cancelled, why.
  final DateTime? expiresAt;
  final String? cancelReason;

  final DateTime createdAt;

  RideRequest copyWith({RequestState? status, String? cancelReason}) => RideRequest(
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
        offerFare: offerFare,
        seats: seats,
        expiresAt: expiresAt,
        cancelReason: cancelReason ?? this.cancelReason,
        rideState: rideState,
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
    this.unreadCount = 0,
    this.rideState = RideStatusState.active,
  });

  final String id;
  final String rideStatusId;
  final List<String> participantIds;
  final List<ChatMessage> messages;

  /// Messages the other party sent that this user has not read yet.
  final int unreadCount;

  /// State of the ride this chat belongs to. Ended rides move the chat
  /// to history and make it read-only.
  final RideStatusState rideState;

  bool get hasUnread => unreadCount > 0;

  bool get isHistory => rideState.isHistory;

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
    this.reviewer,
  });

  final String id;
  final String rideStatusId;
  final String fromUserId;
  final String toUserId;
  final int rating; // 1-5
  final String comment;
  final DateTime createdAt;

  /// Who wrote the review (name + photo), when the server sent it.
  final AppUser? reviewer;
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
    this.status = 'open',
    this.adminNote = '',
    required this.createdAt,
  });

  final String id;
  final String reporterId;
  final String reportedUserId;
  final String? rideStatusId;
  final ReportReason reason;
  final String details;
  final String status;
  final String adminNote;
  final DateTime createdAt;
}

/// Server-computed fare estimate.
class FareEstimate {
  const FareEstimate({
    required this.distanceKm,
    required this.vehicleType,
    required this.baseFare,
    required this.perKm,
    required this.perMinute,
    required this.surgeMultiplier,
    required this.vehicleMultiplier,
    required this.estimatedFare,
    required this.minimumFare,
    required this.commission,
    this.currency = 'PKR',
  });

  final double distanceKm;
  final String vehicleType;
  final double baseFare;
  final double perKm;
  final double perMinute;
  final double surgeMultiplier;
  final double vehicleMultiplier;
  final double estimatedFare;
  final double minimumFare;
  final double commission;
  final String currency;

  bool get hasSurge => surgeMultiplier > 1.0;
}

class Payment {
  const Payment({
    required this.id,
    this.rideStatusId,
    required this.payerId,
    this.payeeId,
    required this.amount,
    this.commission = 0,
    this.method = PaymentMethod.cash,
    this.status = 'paid',
    this.reference = '',
    required this.createdAt,
  });

  final String id;
  final String? rideStatusId;
  final String payerId;
  final String? payeeId;
  final double amount;
  final double commission;
  final PaymentMethod method;
  final String status;
  final String reference;
  final DateTime createdAt;

  double get total => amount;
}

class Wallet {
  const Wallet({
    required this.balance,
    this.currency = 'PKR',
    this.commissionDue = 0,
    this.payments = const [],
  });

  final double balance;
  final String currency;

  /// Commission the driver still owes CO-Ride on fares received.
  final double commissionDue;
  final List<Payment> payments;
}

/// A request to take money out of the wallet. Nothing leaves the balance
/// on the user's word alone: an admin approves (or rejects) it first.
class WithdrawalRequest {
  const WithdrawalRequest({
    required this.id,
    required this.userId,
    this.userName,
    this.userEmail,
    required this.amount,
    this.status = 'pending',
    this.note,
    required this.createdAt,
    this.decidedAt,
  });

  final String id;
  final String userId;
  final String? userName;
  final String? userEmail;
  final double amount;

  /// pending | approved | rejected
  final String status;
  final String? note;
  final DateTime createdAt;
  final DateTime? decidedAt;

  bool get isPending => status == 'pending';
}

class DriverProfile {
  const DriverProfile({
    required this.driverStatus,
    required this.isDriverVerified,
    this.vehicleType = 'car',
    this.vehicleModel,
    this.licenseNumber,
    this.idDocumentUrl,
    this.licenseDocumentUrl,
    this.earningsToday = 0,
    this.earningsWeek = 0,
    this.tripsCompleted = 0,
    this.commissionPaid = 0,
  });

  final DriverStatus driverStatus;
  final bool isDriverVerified;
  final String vehicleType;
  final String? vehicleModel;
  final String? licenseNumber;
  final String? idDocumentUrl;
  final String? licenseDocumentUrl;
  final double earningsToday;
  final double earningsWeek;
  final int tripsCompleted;
  final double commissionPaid;
}

class Earnings {
  const Earnings({
    required this.today,
    required this.week,
    required this.total,
    required this.tripsCompleted,
    required this.commissionPaid,
    this.currency = 'PKR',
    this.recent = const [],
  });

  final double today;
  final double week;
  final double total;
  final int tripsCompleted;
  final double commissionPaid;
  final String currency;
  final List<Payment> recent;
}

class SosEvent {
  const SosEvent({
    required this.id,
    required this.userId,
    this.rideStatusId,
    this.message = '',
    required this.shareToken,
    this.status = 'open',
    required this.createdAt,
    this.userName,
    this.lastLat,
    this.lastLng,
  });

  final String id;
  final String userId;
  final String? rideStatusId;
  final String message;
  final String shareToken;
  final String status;
  final DateTime createdAt;

  /// Set when the alert is read by another participant or through the
  /// public share link: who raised it and where they last were.
  final String? userName;
  final double? lastLat;
  final double? lastLng;

  bool get isResolved => status == 'resolved';
}

class AdminStats {
  const AdminStats({
    required this.users,
    required this.drivers,
    required this.pendingDrivers,
    required this.suspended,
    required this.activeRides,
    required this.openReports,
    required this.openSos,
    required this.paymentsToday,
    required this.revenueTotal,
  });

  final int users;
  final int drivers;
  final int pendingDrivers;
  final int suspended;
  final int activeRides;
  final int openReports;
  final int openSos;
  final double paymentsToday;
  final double revenueTotal;
}

class FareRule {
  const FareRule({    required this.baseFare,
    required this.perKm,
    required this.perMinute,
    required this.minimumFare,
    required this.carMultiplier,
    required this.bikeMultiplier,
    required this.vanMultiplier,
    required this.peakMultiplier,
    required this.nightMultiplier,
    required this.nightStartHour,
    required this.nightEndHour,
    required this.commissionPercent,
  });

  final double baseFare;
  final double perKm;
  final double perMinute;
  final double minimumFare;
  final double carMultiplier;
  final double bikeMultiplier;
  final double vanMultiplier;
  final double peakMultiplier;
  final double nightMultiplier;
  final int nightStartHour;
  final int nightEndHour;
  final double commissionPercent;
}

/// A place resolved through OpenStreetMap's Nominatim search.
class GeoPlace {
  const GeoPlace({required this.name, required this.lat, required this.lon});

  final String name;
  final double lat;
  final double lon;
}

/// One breadcrumb of a participant's live trail.
class TrailPoint {
  const TrailPoint({required this.lat, required this.lng, required this.at});

  final double lat;
  final double lng;
  final DateTime at;
}

/// One participant's last shared position on a ride, plus the recent path
/// they travelled (used to draw the inDrive/Uber-style live trail).
class TrackedPosition {
  const TrackedPosition({
    required this.userId,
    required this.name,
    required this.lat,
    required this.lng,
    required this.updatedAt,
    this.trail = const [],
  });

  final String userId;
  final String name;
  final double lat;
  final double lng;
  final DateTime updatedAt;
  final List<TrailPoint> trail;
}

/// A verified driver who switched driver mode on (with a live position).
class DriverPresence {
  const DriverPresence({
    required this.driver,
    required this.lat,
    required this.lng,
    this.vehicleType = 'car',
    this.seatsAvailable = 1,
    this.online = false,
    this.distanceKm,
  });

  final AppUser? driver;
  final double lat;
  final double lng;
  final String vehicleType;
  final int seatsAvailable;
  final bool online;
  final double? distanceKm;
}

/// One driver bid on a ride-now request.
class HailBid {
  const HailBid({
    required this.id,
    required this.hailId,
    required this.driver,
    this.fare,
    this.message = '',
    this.status = 'offered',
    required this.createdAt,
  });

  final String id;
  final String hailId;
  final AppUser? driver;
  final double? fare;
  final String message;
  final String status;
  final DateTime createdAt;
}

/// A rider asking for a ride now, with the bids drivers placed on it.
class HailRequest {
  const HailRequest({
    required this.id,
    required this.rider,
    required this.originText,
    required this.destinationText,
    this.seats = 1,
    this.offeredFare,
    this.tripType = TripType.oneWay,
    this.status = 'searching',
    required this.createdAt,
    required this.expiresAt,
    this.bids = const [],
    this.distanceKm,
    this.originLat,
    this.originLng,
    this.destinationLat,
    this.destinationLng,
    this.fareMin,
    this.fareMax,
    this.fareEstimate,
    this.rideStatusId,
    this.acceptedFare,
  });

  final String id;
  final AppUser? rider;
  final String originText;
  final String destinationText;
  final int seats;
  final double? offeredFare;
  final TripType tripType;
  final String status;
  final DateTime createdAt;
  final DateTime expiresAt;
  final List<HailBid> bids;
  final double? distanceKm;

  /// Pickup / drop-off points (rounded for drivers until a bid is accepted).
  final double? originLat;
  final double? originLng;
  final double? destinationLat;
  final double? destinationLng;

  /// Allowed fare band for this distance (set by the server).
  final double? fareMin;
  final double? fareMax;
  final double? fareEstimate;
  final String? rideStatusId;
  final double? acceptedFare;

  bool get isSearching => status == 'searching';
  bool get isMatched => status == 'matched';
}

/// What accepting a bid produced: a normal ride and its chat.
class HailMatch {
  const HailMatch({required this.rideStatusId, required this.chatId});

  final String rideStatusId;
  final String chatId;
}

/// A trusted person saved to alert in an emergency.
class EmergencyContact {
  const EmergencyContact({
    required this.id,
    required this.name,
    required this.phone,
    this.relation = '',
  });

  final String id;
  final String name;
  final String phone;
  final String relation;
}

/// Server-computed distance and fare band for a route.
class HailEstimate {
  const HailEstimate({
    required this.distanceKm,
    this.fareMin,
    this.fareMax,
    this.fareEstimate,
  });

  final double distanceKm;
  final double? fareMin;
  final double? fareMax;
  final double? fareEstimate;
}
