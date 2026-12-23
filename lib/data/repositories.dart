import '../core/security.dart';
import '../core/validation.dart';
import '../models/models.dart';

/// Repository interfaces. The app runs on [DemoRideRepository] (demo-only)
/// by default; the real path is the CO-Ride API — see
/// [ApiRideRepository] in api_repository.dart, same interface, no screen
/// changes when switching backends.

abstract class AuthRepository {
  /// Signs in an existing account with email + password and returns the
  /// signed-in user. Throws a [StateError] with a user-safe message on
  /// bad credentials.
  Future<AppUser> signIn({
    required String email,
    required String password,
  });

  /// Creates an account and returns the signed-in user.
  Future<AppUser> signUp({
    required String name,
    required String email,
    required String password,
    String? gender,
  });

  Future<AppUser?> currentUser();
  Future<void> signOut();
  Future<AppUser> updateProfile(AppUser user);
}

abstract class RideRepository {
  Future<List<RideStatus>> feed({
    String? destinationQuery,
    String? originQuery,
    DateTime? from,
    DateTime? to,
    bool packageOkOnly = false,
    String? viewerId,
  });

  Future<RideStatus?> getStatus(String id);

  /// Statuses posted by [userId], newest first. Unlike [feed], this also
  /// returns full/expired statuses so the poster can still manage them.
  Future<List<RideStatus>> myStatuses(String userId);

  Future<RideStatus> postStatus(RideStatus draft);
  Future<RideStatus> updateStatus(RideStatus status);
  Future<void> cancelStatus(String id, String userId);
  Future<RideStatus> completeStatus(String id, String userId);

  Future<RideRequest> requestToJoin({
    required String rideStatusId,
    required String requesterId,
    String message = '',
    RequestType requestType = RequestType.companion,
    String? packageDescription,
    PackageSize? packageSize,
    double? packageWeightKg,
    String? dropOffContact,
    double? offerFare,
    int seats = 1,
  });
  Future<List<RideRequest>> incomingRequests(String userId);
  Future<List<RideRequest>> sentRequests(String userId);
  Future<RideRequest> respondToRequest({
    required String requestId,
    required String posterId,
    required bool accept,
  });
  Future<RideRequest> cancelRequest({
    required String requestId,
    required String reason,
    /// Inside 3 hours of departure: pay the 20% fee instead of being
    /// marked as a last-minute opt-out.
    bool payPenalty = false,
  });

  /// The poster removes an accepted companion (wrong person accepted by
  /// mistake). The seat is freed and the ride reopens.
  Future<RideRequest> removeCompanion(String requestId);

  Future<AppUser?> getUser(String id);
  Future<List<AppUser>> usersByIds(List<String> ids);

  Future<Review> submitReview(Review review);
  Future<List<Review>> reviewsForUser(String userId);

  Future<void> reportUser(Report report);
  Future<void> blockUser(String blockerId, String blockedId);
  Future<void> unblockUser(String blockerId, String blockedId);
  Future<Set<String>> blockedBy(String userId);
  Future<Set<String>> blockedMe(String userId);

  /// People marked as favourite rider/driver, newest first.
  Future<List<AppUser>> favorites(String userId);

  /// Adds or removes [targetId]; returns true when it is now a favourite.
  Future<bool> toggleFavorite({
    required String userId,
    required String targetId,
  });
}

abstract class ChatRepository {
  Future<ChatThread?> threadForRide(String rideStatusId, String userId);
  Future<List<ChatThread>> threadsForUser(String userId);

  /// Total unread messages across all chats (for the tab badge).
  Future<int> unreadCount(String userId);
  Future<void> markRead(String threadId, String userId);
  Future<ChatThread> sendMessage({
    required String threadId,
    required String senderId,
    required String text,
  });
}

/// In-memory demo implementation. Seeds realistic Pakistani intercity
/// statuses. Enforces the same rules the server must enforce:
/// - OTP-verified session required to post/request (callers pass a userId;
///   the demo auth flow sets it — see DemoAuthRepository).
/// - Max 3 statuses/day, max 5 requests/hour per user.
/// - Blocked users never see each other's statuses and cannot request.
/// - A request is accepted only while spots remain and the status is live.
/// - Chat unlocks only after acceptance.
class DemoRideRepository implements RideRepository {
  DemoRideRepository();

  final Map<String, AppUser> users = {};
  final Map<String, RideStatus> statuses = {};
  final Map<String, RideRequest> requests = {};
  final Map<String, List<Review>> reviews = {};
  final List<Report> reports = [];
  final Map<String, Set<String>> _blocks = {}; // blocker -> blocked set

  final Map<String, RateLimiter> _statusLimiters = {};
  final Map<String, RateLimiter> _requestLimiters = {};

  RateLimiter _statusLimiter(String userId) => _statusLimiters.putIfAbsent(
        userId,
        () => RateLimiter(maxActions: 3, window: const Duration(days: 1)),
      );

  RateLimiter _requestLimiter(String userId) => _requestLimiters.putIfAbsent(
        userId,
        () => RateLimiter(maxActions: 5, window: const Duration(hours: 1)),
      );

  int _seq = 0;
  String _nextId(String prefix) => '$prefix-${++_seq}-${DateTime.now().millisecondsSinceEpoch}';

  bool _isBlockedEitherWay(String a, String b) =>
      (_blocks[a]?.contains(b) ?? false) ||
      (_blocks[b]?.contains(a) ?? false);

  @override
  Future<List<RideStatus>> feed({
    String? destinationQuery,
    String? originQuery,
    DateTime? from,
    DateTime? to,
    bool packageOkOnly = false,
    String? viewerId,
  }) async {
    final now = DateTime.now();
    var list = statuses.values.where((s) {
      if (s.effectiveStateAt(now) != RideStatusState.active) return false;
      if (packageOkOnly && !s.acceptsPackage) return false;
      if (viewerId != null && _isBlockedEitherWay(viewerId, s.userId)) {
        return false;
      }
      if (destinationQuery != null && destinationQuery.trim().isNotEmpty) {
        if (!s.destinationText
            .toLowerCase()
            .contains(destinationQuery.trim().toLowerCase())) {
          return false;
        }
      }
      if (originQuery != null && originQuery.trim().isNotEmpty) {
        if (!s.originText.toLowerCase().contains(originQuery.trim().toLowerCase())) {
          return false;
        }
      }
      if (from != null && s.departureTime.isBefore(from)) return false;
      if (to != null && s.departureTime.isAfter(to)) return false;
      return true;
    }).toList();
    list.sort((a, b) => a.departureTime.compareTo(b.departureTime));
    return list;
  }

  @override
  Future<RideStatus?> getStatus(String id) async => statuses[id];

  @override
  Future<List<RideStatus>> myStatuses(String userId) async {
    final list = statuses.values
        .where((s) => s.userId == userId)
        .toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  }

  @override
  Future<RideStatus> postStatus(RideStatus draft) async {
    // PROFILE GATING (repository level): an incomplete profile cannot
    // post, even if a caller bypasses the UI. Feed stays public.
    final poster = users[draft.userId];
    if (poster == null || !poster.isProfileComplete) {
      throw StateError(
          'Complete your profile (name and city) before posting a status.');
    }
    final err = validateDeparture(draft.departureTime) ??
        validateCompanionLimit(draft.companionLimit) ??
        validatePlaceName(draft.originText, 'Origin') ??
        validatePlaceName(draft.destinationText, 'Destination') ??
        validateNotes(draft.notes);
    if (err != null) throw StateError(err);
    // Package terms are a short free-text note, capped and sanitised
    // like every other free text field.
    if (draft.packageTerms.length > 200) {
      throw StateError('Package terms must be 200 characters or fewer.');
    }
    if (!_statusLimiter(draft.userId).tryTake()) {
      throw StateError(
          'You have posted 3 statuses today. Try again tomorrow.');
    }
    final clean = draft.copyWith(
      notes: sanitiseFreeText(draft.notes),
    );
    final saved = RideStatus(
      id: _nextId('ride'),
      userId: clean.userId,
      originText: clean.originText.trim(),
      originLat: clean.originLat,
      originLng: clean.originLng,
      destinationText: clean.destinationText.trim(),
      destinationLat: clean.destinationLat,
      destinationLng: clean.destinationLng,
      departureTime: clean.departureTime,
      returnTime: clean.isRoundTrip ? clean.returnTime : null,
      tripType: clean.tripType,
      notes: clean.notes,
      companionLimit: clean.companionLimit,
      companionsAccepted: 0,
      genderPreference: clean.genderPreference,
      hasVehicle: clean.hasVehicle,
      vehicleDetails: clean.vehicleDetails == null
          ? null
          : sanitiseFreeText(clean.vehicleDetails!, maxLength: 80),
      fareSplit: clean.fareSplit,
      postType: clean.postType,
      tags: List.of(clean.tags),
      acceptsPackage: clean.acceptsPackage,
      packageTerms: sanitiseFreeText(clean.packageTerms, maxLength: 200),
      state: RideStatusState.active,
      createdAt: DateTime.now(),
    );
    statuses[saved.id] = saved;
    return saved;
  }

  @override
  Future<RideStatus> updateStatus(RideStatus status) async {
    final existing = statuses[status.id];
    if (existing == null) throw StateError('Status not found.');
    if (existing.state != RideStatusState.active) {
      throw StateError('Only a live status can be edited.');
    }
    final err = validateDeparture(status.departureTime) ??
        validateCompanionLimit(status.companionLimit) ??
        validateNotes(status.notes);
    if (err != null) throw StateError(err);
    if (status.companionLimit < existing.companionsAccepted) {
      throw StateError('Limit cannot go below companions already accepted.');
    }
    final updated = existing.copyWith(
      originText: status.originText.trim(),
      destinationText: status.destinationText.trim(),
      departureTime: status.departureTime,
      returnTime: status.isRoundTrip ? status.returnTime : null,
      clearReturnTime: !status.isRoundTrip,
      tripType: status.tripType,
      notes: sanitiseFreeText(status.notes),
      companionLimit: status.companionLimit,
      genderPreference: status.genderPreference,
      hasVehicle: status.hasVehicle,
      vehicleDetails: status.vehicleDetails,
      fareSplit: status.fareSplit,
      postType: status.postType,
      tags: status.tags,
      acceptsPackage: status.acceptsPackage,
      packageTerms: sanitiseFreeText(status.packageTerms, maxLength: 200),
    );
    statuses[status.id] = updated;
    return updated;
  }

  @override
  Future<void> cancelStatus(String id, String userId) async {
    final existing = statuses[id];
    if (existing == null) throw StateError('Status not found.');
    if (existing.userId != userId) {
      throw StateError('Only the poster can cancel a status.');
    }
    statuses[id] = existing.copyWith(state: RideStatusState.cancelled);
  }

  @override
  Future<RideStatus> completeStatus(String id, String userId) async {
    final existing = statuses[id];
    if (existing == null) throw StateError('Status not found.');
    if (existing.userId != userId) {
      throw StateError('Only the poster can complete this ride.');
    }
    if (existing.state != RideStatusState.matched &&
        existing.state != RideStatusState.full) {
      throw StateError('Only a matched ride can be completed.');
    }
    final done = existing.copyWith(state: RideStatusState.completed);
    statuses[id] = done;
    return done;
  }

  @override
  Future<RideRequest> requestToJoin({
    required String rideStatusId,
    required String requesterId,
    String message = '',
    RequestType requestType = RequestType.companion,
    String? packageDescription,
    PackageSize? packageSize,
    double? packageWeightKg,
    String? dropOffContact,
    double? offerFare,
    int seats = 1,
  }) async {
    // PROFILE GATING (repository level): an incomplete profile cannot
    // request either. The poster sees the request type (passenger or
    // package) before deciding.
    final requester = users[requesterId];
    if (requester == null || !requester.isProfileComplete) {
      throw StateError(
          'Complete your profile (name and city) before requesting to join.');
    }
    final status = statuses[rideStatusId];
    if (status == null) throw StateError('Status not found.');
    if (requestType == RequestType.package) {
      // A package request only works on a status whose poster is
      // willing to carry a package. The poster has the final say.
      if (!status.acceptsPackage) {
        throw StateError('This poster is not carrying packages on this trip.');
      }
      final pkgErr = validatePackageDescription(packageDescription ?? '') ??
          validatePackageWeight(packageWeightKg);
      if (pkgErr != null) throw StateError(pkgErr);
      if (packageSize == null) {
        throw StateError('Choose the package size.');
      }
    }
    if (status.userId == requesterId) {
      throw StateError('You cannot request to join your own status.');
    }
    if (_isBlockedEitherWay(requesterId, status.userId)) {
      throw StateError('You cannot request this status.');
    }
    if (status.effectiveStateAt(DateTime.now()) != RideStatusState.active) {
      throw StateError('This status is no longer open.');
    }
    if (status.isFull) throw StateError('No spots left on this status.');
    final wanted = requestType == RequestType.package ? 1 : seats;
    if (wanted < 1 || wanted > status.spotsLeft) {
      throw StateError(
          'Only ${status.spotsLeft} seat${status.spotsLeft == 1 ? '' : 's'} left on this status.');
    }
    final msgErr = validateRequestMessage(message);
    if (msgErr != null) throw StateError(msgErr);
    if (!_requestLimiter(requesterId).tryTake()) {
      throw StateError(
          'Too many requests. You can send 5 requests per hour.');
    }
    final already = requests.values.any((r) =>
        r.rideStatusId == rideStatusId &&
        r.requesterId == requesterId &&
        r.status == RequestState.pending);
    if (already) throw StateError('You already have a pending request here.');
    final req = RideRequest(
      id: _nextId('req'),
      rideStatusId: rideStatusId,
      requesterId: requesterId,
      message: sanitiseFreeText(message, maxLength: 200),
      status: RequestState.pending,
      requestType: requestType,
      packageDescription: packageDescription == null
          ? null
          : sanitiseFreeText(packageDescription, maxLength: 120),
      packageSize: packageSize,
      packageWeightKg: packageWeightKg,
      dropOffContact: dropOffContact == null
          ? null
          : sanitiseFreeText(dropOffContact, maxLength: 60),
      offerFare: offerFare,
      seats: wanted,
      createdAt: DateTime.now(),
    );
    requests[req.id] = req;
    return req;
  }

  @override
  Future<List<RideRequest>> incomingRequests(String userId) async {
    final mine = statuses.values
        .where((s) => s.userId == userId)
        .map((s) => s.id)
        .toSet();
    final list = requests.values
        .where((r) => mine.contains(r.rideStatusId))
        .toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  }

  @override
  Future<List<RideRequest>> sentRequests(String userId) async {
    final list = requests.values
        .where((r) => r.requesterId == userId)
        .toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  }

  @override
  Future<RideRequest> respondToRequest({
    required String requestId,
    required String posterId,
    required bool accept,
  }) async {
    final req = requests[requestId];
    if (req == null) throw StateError('Request not found.');
    final status = statuses[req.rideStatusId];
    if (status == null) throw StateError('Status not found.');
    if (status.userId != posterId) {
      throw StateError('Only the poster can answer a request.');
    }
    if (req.status != RequestState.pending) {
      throw StateError('This request has already been answered.');
    }
    if (accept) {
      if (status.effectiveStateAt(DateTime.now()) != RideStatusState.active) {
        throw StateError('This status is no longer open.');
      }
      if (status.isFull) throw StateError('No spots left on this status.');
      final seats = req.requestType == RequestType.package ? 1 : req.seats;
      if (status.companionsAccepted + seats > status.companionLimit) {
        throw StateError('Not enough seats left on this status.');
      }
      final updated = status.copyWith(
        companionsAccepted: status.companionsAccepted + seats,
        state: status.companionsAccepted + seats >= status.companionLimit
            ? RideStatusState.full
            : RideStatusState.matched,
      );
      statuses[status.id] = updated;
    }
    final answered = req.copyWith(
      status: accept ? RequestState.accepted : RequestState.declined,
    );
    requests[requestId] = answered;
    return answered;
  }

  @override
  Future<RideRequest> cancelRequest({
    required String requestId,
    required String reason,
    bool payPenalty = false,
  }) async {
    final req = requests[requestId];
    if (req == null) throw StateError('Request not found.');
    if (req.status != RequestState.pending &&
        req.status != RequestState.accepted) {
      throw StateError('Only a pending or accepted request can be cancelled.');
    }
    if (req.status == RequestState.accepted) {
      // Leaving frees the seat and reopens the ride, like the server does.
      final status = statuses[req.rideStatusId];
      if (status != null) {
        final left = status.companionsAccepted -
            (req.requestType == RequestType.package ? 1 : req.seats);
        statuses[status.id] = status.copyWith(
          companionsAccepted: left < 0 ? 0 : left,
          state: left <= 0 ? RideStatusState.active : RideStatusState.matched,
        );
      }
    }
    final cancelled = req.copyWith(
      status: RequestState.cancelled,
      cancelReason: reason.trim().isEmpty ? 'Cancelled by requester' : reason,
    );
    requests[requestId] = cancelled;
    return cancelled;
  }

  @override
  Future<RideRequest> removeCompanion(String requestId) async {
    final req = requests[requestId];
    if (req == null) throw StateError('Request not found.');
    if (req.status != RequestState.accepted) {
      throw StateError('Only an accepted companion can be removed.');
    }
    final status = statuses[req.rideStatusId];
    if (status != null) {
      final left = status.companionsAccepted -
          (req.requestType == RequestType.package ? 1 : req.seats);
      statuses[status.id] = status.copyWith(
        companionsAccepted: left < 0 ? 0 : left,
        state: left <= 0 ? RideStatusState.active : RideStatusState.matched,
      );
    }
    final removed = req.copyWith(
      status: RequestState.cancelled,
      cancelReason: 'Removed by the driver',
    );
    requests[requestId] = removed;
    return removed;
  }

  @override
  Future<AppUser?> getUser(String id) async => users[id];

  @override
  Future<List<AppUser>> usersByIds(List<String> ids) async =>
      ids.map((id) => users[id]).whereType<AppUser>().toList();

  @override
  Future<Review> submitReview(Review review) async {
    if (review.rating < 1 || review.rating > 5) {
      throw StateError('Rating must be 1–5.');
    }
    final status = statuses[review.rideStatusId];
    if (status == null) throw StateError('Ride not found.');
    final involved = status.userId == review.fromUserId ||
        requests.values.any((r) =>
            r.rideStatusId == review.rideStatusId &&
            r.status == RequestState.accepted &&
            (r.requesterId == review.fromUserId ||
                status.userId == review.fromUserId));
    if (!involved) {
      throw StateError('You can only review a trip you were part of.');
    }
    final duplicate = reviews[review.toUserId]?.any((r) =>
        r.rideStatusId == review.rideStatusId &&
        r.fromUserId == review.fromUserId);
    if (duplicate == true) {
      throw StateError('You have already reviewed this trip.');
    }
    final saved = Review(
      id: _nextId('rev'),
      rideStatusId: review.rideStatusId,
      fromUserId: review.fromUserId,
      toUserId: review.toUserId,
      rating: review.rating,
      comment: sanitiseFreeText(review.comment, maxLength: 300),
      createdAt: DateTime.now(),
      reviewer: users[review.fromUserId],
    );
    reviews.putIfAbsent(review.toUserId, () => []).add(saved);
    final target = users[review.toUserId];
    if (target != null) {
      final all = reviews[review.toUserId]!;
      final avg = all.map((r) => r.rating).reduce((a, b) => a + b) / all.length;
      users[review.toUserId] = target.copyWith(
        rating: double.parse(avg.toStringAsFixed(1)),
        ratingCount: all.length,
      );
    }
    return saved;
  }

  @override
  Future<List<Review>> reviewsForUser(String userId) async =>
      (reviews[userId] ?? const <Review>[])
          .map(
            (r) => r.reviewer != null
                ? r
                : Review(
                    id: r.id,
                    rideStatusId: r.rideStatusId,
                    fromUserId: r.fromUserId,
                    toUserId: r.toUserId,
                    rating: r.rating,
                    comment: r.comment,
                    createdAt: r.createdAt,
                    reviewer: users[r.fromUserId],
                  ),
          )
          .toList();

  @override
  Future<void> reportUser(Report report) async {
    reports.add(report);
  }

  @override
  Future<void> blockUser(String blockerId, String blockedId) async {
    if (blockerId == blockedId) throw StateError('You cannot block yourself.');
    _blocks.putIfAbsent(blockerId, () => {}).add(blockedId);
  }

  @override
  Future<void> unblockUser(String blockerId, String blockedId) async {
    _blocks[blockerId]?.remove(blockedId);
  }

  @override
  Future<Set<String>> blockedBy(String userId) async =>
      Set.of(_blocks[userId] ?? {});

  final Map<String, Set<String>> _favorites = {};

  @override
  Future<List<AppUser>> favorites(String userId) async {
    final ids = _favorites[userId] ?? const <String>{};
    return ids.map((id) => users[id]).whereType<AppUser>().toList();
  }

  @override
  Future<bool> toggleFavorite({
    required String userId,
    required String targetId,
  }) async {
    if (userId == targetId) {
      throw StateError('You cannot favourite yourself.');
    }
    final set = _favorites.putIfAbsent(userId, () => <String>{});
    if (set.remove(targetId)) return false;
    set.add(targetId);
    return true;
  }

  @override
  Future<Set<String>> blockedMe(String userId) async {
    final out = <String>{};
    _blocks.forEach((blocker, blocked) {
      if (blocked.contains(userId)) out.add(blocker);
    });
    return out;
  }
}

/// Demo chat repository. A thread exists only for an ACCEPTED request —
/// [threadForRide] returns null otherwise, so chat can never open early.
class DemoChatRepository implements ChatRepository {
  DemoChatRepository(this.rides);

  final DemoRideRepository rides;
  final Map<String, ChatThread> _threads = {};
  int _seq = 0;

  @override
  Future<ChatThread?> threadForRide(String rideStatusId, String userId) async {
    final existing = _threads.values.where(
      (t) => t.rideStatusId == rideStatusId && t.participantIds.contains(userId),
    );
    if (existing.isNotEmpty) return existing.first;
    final accepted = rides.requests.values.any((r) =>
        r.rideStatusId == rideStatusId &&
        r.status == RequestState.accepted &&
        (r.requesterId == userId ||
            rides.statuses[rideStatusId]?.userId == userId));
    if (!accepted) return null;
    final status = rides.statuses[rideStatusId]!;
    final other = rides.requests.values
        .firstWhere((r) =>
            r.rideStatusId == rideStatusId &&
            r.status == RequestState.accepted)
        .requesterId;
    final thread = ChatThread(
      id: 'chat-${++_seq}',
      rideStatusId: rideStatusId,
      participantIds: [status.userId, other],
      rideState: status.state,
    );
    _threads[thread.id] = thread;
    return thread;
  }

  @override
  Future<List<ChatThread>> threadsForUser(String userId) async {
    // Materialise a thread for every accepted request that involves this
    // user, whether they are the poster or the requester. Without this the
    // chat list would stay empty until something else happened to open the
    // thread, so the poster could never reach the chat after accepting.
    for (final req in rides.requests.values) {
      if (req.status != RequestState.accepted) continue;
      final status = rides.statuses[req.rideStatusId];
      if (status == null) continue;
      if (status.userId != userId && req.requesterId != userId) continue;
      final exists = _threads.values.any((t) =>
          t.rideStatusId == req.rideStatusId &&
          t.participantIds.contains(status.userId) &&
          t.participantIds.contains(req.requesterId));
      if (exists) continue;
      final thread = ChatThread(
        id: 'chat-${++_seq}',
        rideStatusId: req.rideStatusId,
        participantIds: [status.userId, req.requesterId],
        rideState: status.state,
      );
      _threads[thread.id] = thread;
    }
    final list = _threads.values
        .where((t) => t.participantIds.contains(userId))
        .toList()
      ..sort((a, b) {
        final at = a.lastMessage?.timestamp ??
            DateTime.fromMillisecondsSinceEpoch(0);
        final bt = b.lastMessage?.timestamp ??
            DateTime.fromMillisecondsSinceEpoch(0);
        return bt.compareTo(at);
      });
    return list;
  }

  @override
  Future<ChatThread> sendMessage({
    required String threadId,
    required String senderId,
    required String text,
  }) async {
    final thread = _threads[threadId];
    if (thread == null) throw StateError('Chat not found.');    if (!thread.participantIds.contains(senderId)) {
      throw StateError('You are not part of this chat.');
    }
    final err = validateChatMessage(text);
    if (err != null) throw StateError(err);
    final msg = ChatMessage(
      id: 'msg-${DateTime.now().millisecondsSinceEpoch}',
      senderId: senderId,
      text: sanitiseFreeText(text, maxLength: 1000),
      timestamp: DateTime.now(),
    );
    final updated = ChatThread(
      id: thread.id,
      rideStatusId: thread.rideStatusId,
      participantIds: thread.participantIds,
      messages: [...thread.messages, msg],
      unreadCount: thread.unreadCount,
      rideState: thread.rideState,
    );
    _threads[threadId] = updated;
    return updated;
  }

  @override
  Future<int> unreadCount(String userId) async => 0;

  @override
  Future<void> markRead(String threadId, String userId) async {}
}
