import '../core/validation.dart';
import '../models/models.dart';
import 'api_client.dart';
import 'api_mappers.dart';
import 'repositories.dart';
import 'session_store.dart';

/// API-backed repositories: the real path. They talk to the CO-Ride
/// PHP API (see php/) and implement the same interfaces as the demo
/// repositories, so no screen changes when switching backends.

/// Maps the API's `ride_state` string onto the app enum.
RideStatusState _rideState(Object? value) =>
    RideStatusState.values.firstWhere(
      (s) => s.name == value,
      orElse: () => RideStatusState.active,
    );

class ApiAuthRepository implements AuthRepository {
  ApiAuthRepository(this.client, this.session);

  final ApiClient client;
  final SessionStore session;

  @override
  Future<AppUser> signIn({
    required String email,
    required String password,
  }) async {
    final emailErr = validateEmail(email);
    if (emailErr != null) throw StateError(emailErr);
    final data = await client.post(
      '/auth/login.php',
      body: {'email': normaliseEmail(email), 'password': password},
      auth: false,
    ) as Map<String, dynamic>;
    await _persist(data);
    return userFromJson(data['user'] as Map<String, dynamic>);
  }

  @override
  Future<AppUser> signUp({
    required String name,
    required String email,
    required String password,
    String? gender,
  }) async {
    final nameErr = validateDisplayName(name);
    if (nameErr != null) throw StateError(nameErr);
    final emailErr = validateEmail(email);
    if (emailErr != null) throw StateError(emailErr);
    final passwordErr = validatePassword(password);
    if (passwordErr != null) throw StateError(passwordErr);
    final data = await client.post(
      '/auth/signup.php',
      body: {
        'name': name.trim(),
        'email': normaliseEmail(email),
        'password': password,
        if (gender != null) 'gender': gender,
      },
      auth: false,
    ) as Map<String, dynamic>;
    await _persist(data);
    return userFromJson(data['user'] as Map<String, dynamic>);
  }

  Future<void> _persist(Map<String, dynamic> data) async {
    await session.saveApiTokens(
      accessToken: data['access_token'] as String,
      refreshToken: data['refresh_token'] as String,
    );
    final user = userFromJson(data['user'] as Map<String, dynamic>);
    await session.saveSession(
      userId: user.id,
      token: data['access_token'] as String,
    );
  }

  @override
  Future<AppUser?> currentUser() async {
    final token = await session.readAccessToken();
    if (token == null) return null;
    try {
      final data = await client.get('/auth/me.php');
      return userFromJson(data as Map<String, dynamic>);
    } catch (_) {
      // Unreachable server, rejected certificate or bad token: treat as
      // signed out instead of blocking the splash forever.
      return null;
    }
  }

  @override
  Future<void> signOut() async {
    // Revoke the refresh token server-side so the session actually ends;
    // best-effort with a short cap so sign-out never hangs offline.
    try {
      final refreshToken = await session.readRefreshToken();
      if (refreshToken != null) {
        await client
            .post('/auth/logout.php', body: {'refresh_token': refreshToken})
            .timeout(const Duration(seconds: 3));
      }
    } catch (_) {
      // Local sign-out proceeds regardless.
    }
    await session.clear();
  }

  @override
  Future<AppUser> updateProfile(AppUser user) async {
    final data = await client.patch('/auth/profile.php', body: {
      'name': user.name,
      'photo_url': user.photoUrl,
      'city': user.city,
      'bio': user.bio,
      'gender': user.gender,
    });
    return userFromJson(data as Map<String, dynamic>);
  }
}

class ApiRideRepository implements RideRepository {
  ApiRideRepository(this.client);

  final ApiClient client;

  @override
  Future<List<RideStatus>> feed({
    String? destinationQuery,
    String? originQuery,
    DateTime? from,
    DateTime? to,
    bool packageOkOnly = false,
    String? viewerId,
  }) async {
    final query = <String, String>{};
    if (destinationQuery != null && destinationQuery.isNotEmpty) {
      query['destination'] = destinationQuery;
    }
    if (originQuery != null && originQuery.isNotEmpty) {
      query['origin'] = originQuery;
    }
    if (from != null) query['date_from'] = from.toIso8601String();
    if (to != null) query['date_to'] = to.toIso8601String();
    if (packageOkOnly) query['package_ok_only'] = 'true';
    final data = await client.get('/statuses/list.php', query: query) as List;
    return data
        .map((e) => statusFromJson(e as Map<String, dynamic>).status)
        .toList();
  }

  @override
  Future<RideStatus?> getStatus(String id) async {
    try {
      final data = await client.get('/statuses/get.php?id=$id');
      return statusFromJson(data as Map<String, dynamic>).status;
    } on ApiException catch (e) {
      if (e.statusCode == 404) return null;
      rethrow;
    }
  }

  @override
  Future<List<RideStatus>> myStatuses(String userId) async {
    final data = await client.get('/statuses/mine.php') as List;
    return data
        .map((e) => statusFromJson(e as Map<String, dynamic>).status)
        .toList();
  }

  @override
  Future<RideStatus> postStatus(RideStatus draft) async {
    final data = await client.post('/statuses/create.php', body: statusToJson(draft));
    return statusFromJson(data as Map<String, dynamic>).status;
  }

  @override
  Future<RideStatus> updateStatus(RideStatus status) async {
    final data =
        await client.patch('/statuses/update.php?id=${status.id}', body: statusToJson(status));
    return statusFromJson(data as Map<String, dynamic>).status;
  }

  @override
  Future<void> cancelStatus(String id, String userId) async {
    await client.delete('/statuses/cancel.php?id=$id');
  }

  @override
  Future<RideStatus> completeStatus(String id, String userId) async {
    final data = await client.post('/statuses/complete.php?id=$id');
    return statusFromJson(data as Map<String, dynamic>).status;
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
    final data = await client.post(
      '/requests/create.php',
      body: {
        'ride_status_id': rideStatusId,
        ...requestToJson(
          message: message,
          requestType: requestType,
          packageDescription: packageDescription,
          packageSize: packageSize,
          packageWeightKg: packageWeightKg,
          dropOffContact: dropOffContact,
          offerFare: offerFare,
          seats: seats,
          contentsDeclared: requestType == RequestType.package,
        ),
      },
    );
    return requestFromJson(data as Map<String, dynamic>).request;
  }

  @override
  Future<List<RideRequest>> incomingRequests(String userId) async {
    final data = await client.get('/requests/incoming.php') as List;
    return data
        .map((e) => requestFromJson(e as Map<String, dynamic>).request)
        .toList();
  }

  @override
  Future<List<RideRequest>> sentRequests(String userId) async {
    final data = await client.get('/requests/mine.php') as List;
    return data
        .map((e) => requestFromJson(e as Map<String, dynamic>).request)
        .toList();
  }

  @override
  Future<RideRequest> respondToRequest({
    required String requestId,
    required String posterId,
    required bool accept,
  }) async {
    final data = await client.post(
      '/requests/${accept ? 'accept' : 'decline'}.php?id=$requestId',
    );
    return requestFromJson(data as Map<String, dynamic>).request;
  }

  @override
  Future<RideRequest> cancelRequest({
    required String requestId,
    required String reason,
    bool payPenalty = false,
  }) async {
    final data = await client.post(
      '/requests/cancel.php?id=$requestId',
      body: {
        'reason': reason,
        if (payPenalty) 'pay_penalty': true,
      },
    );
    return requestFromJson(data as Map<String, dynamic>).request;
  }

  @override
  Future<RideRequest> removeCompanion(String requestId) async {
    final data = await client.post('/requests/remove.php?id=$requestId');
    return requestFromJson(data as Map<String, dynamic>).request;
  }

  @override
  Future<AppUser?> getUser(String id) async {
    try {
      final data = await client.get('/users/get.php?id=$id');
      return userFromJson(data as Map<String, dynamic>);
    } on ApiException catch (e) {
      if (e.statusCode == 404) return null;
      rethrow;
    }
  }

  @override
  Future<List<AppUser>> usersByIds(List<String> ids) async {
    final users = <AppUser>[];
    for (final id in ids) {
      final user = await getUser(id);
      if (user != null) users.add(user);
    }
    return users;
  }

  @override
  Future<Review> submitReview(Review review) async {
    final data = await client.post('/reviews/create.php', body: {
      'ride_status_id': review.rideStatusId,
      'to_user_id': review.toUserId,
      'rating': review.rating,
      'comment': review.comment,
    });
    return reviewFromJson(data as Map<String, dynamic>);
  }

  @override
  Future<List<Review>> reviewsForUser(String userId) async {
    final data = await client.get('/users/reviews.php?id=$userId') as List;
    return data
        .map((e) => reviewFromJson(e as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<void> reportUser(Report report) async {
    await client.post('/reports/create.php', body: {
      'reported_user_id': report.reportedUserId,
      'ride_status_id': report.rideStatusId,
      'reason': report.reason.name,
      'details': report.details,
      'block': false,
    });
  }

  @override
  Future<void> blockUser(String blockerId, String blockedId) async {
    await client.post('/blocks/create.php', body: {'blocked_id': blockedId});
  }

  @override
  Future<void> unblockUser(String blockerId, String blockedId) async {
    await client.delete('/blocks/delete.php?blocked_id=$blockedId');
  }

  @override
  Future<Set<String>> blockedBy(String userId) async {
    final data = await client.get('/blocks/list.php') as List;
    return data.map((e) => e.toString()).toSet();
  }

  @override
  Future<List<AppUser>> favorites(String userId) async {
    final data = await client.get('/favorites/list.php') as List;
    return data
        .map((e) => userFromJson(e as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<bool> toggleFavorite({
    required String userId,
    required String targetId,
  }) async {
    final current = await favorites(userId);
    if (current.any((u) => u.id == targetId)) {
      await client.delete('/favorites/delete.php?favorite_user_id=$targetId');
      return false;
    }
    await client.post(
      '/favorites/create.php',
      body: {'favorite_user_id': targetId},
    );
    return true;
  }

  @override
  Future<Set<String>> blockedMe(String userId) async {
    // No endpoint exposes who blocked the viewer (by design).
    return {};
  }
}

class ApiChatRepository implements ChatRepository {
  ApiChatRepository(this.client);

  final ApiClient client;

  /// Messages already seen per chat, for incremental `after_id` fetches.
  /// Polls used to re-download every chat's full history each tick; now
  /// only messages newer than the last seen id cross the wire. Merging
  /// dedupes by id, so this stays correct even against a server that
  /// ignores `after_id` and returns the full list. Demo mode uses its
  /// own repository and is untouched.
  final Map<String, List<ChatMessage>> _messageCache = {};

  @override
  Future<ChatThread?> threadForRide(String rideStatusId, String userId) async {
    final threads = await threadsForUser(userId);
    for (final t in threads) {
      if (t.rideStatusId == rideStatusId) return t;
    }
    return null;
  }

  @override
  Future<List<ChatThread>> threadsForUser(String userId) async {
    final data = await client.get('/chats/list.php') as List;
    final threads = <ChatThread>[];
    for (final item in data) {
      final chat = item as Map<String, dynamic>;
      final messages = await _messages(chat['id'] as String);
      threads.add(ChatThread(
        id: chat['id'] as String,
        rideStatusId: chat['ride_status_id'] as String,
        participantIds: (chat['participant_ids'] as List)
            .map((e) => e.toString())
            .toList(),
        messages: messages,
        unreadCount: chat['unread_count'] as int? ?? 0,
        rideState: _rideState(chat['ride_state']),
      ));
    }
    return threads;
  }

  Future<List<ChatMessage>> _messages(String chatId) async {
    final cached = _messageCache[chatId] ?? const <ChatMessage>[];
    final lastId = cached.isEmpty ? null : int.tryParse(cached.last.id);
    final path = lastId == null
        ? '/chats/messages.php?chat_id=$chatId'
        : '/chats/messages.php?chat_id=$chatId&after_id=$lastId';
    final data = await client.get(path) as List;
    final fetched = data
        .map((e) => messageFromJson(e as Map<String, dynamic>))
        .toList();
    if (cached.isEmpty) {
      _messageCache[chatId] = fetched;
      return fetched;
    }
    final known = cached.map((m) => m.id).toSet();
    final merged = [
      ...cached,
      ...fetched.where((m) => !known.contains(m.id)),
    ]..sort((a, b) =>
        (int.tryParse(a.id) ?? 0).compareTo(int.tryParse(b.id) ?? 0));
    // Bound memory on very long chats; the cursor (last id) is kept.
    final trimmed =
        merged.length > 500 ? merged.sublist(merged.length - 500) : merged;
    _messageCache[chatId] = trimmed;
    return trimmed;
  }

  @override
  Future<ChatThread> sendMessage({
    required String threadId,
    required String senderId,
    required String text,
  }) async {
    await client.post('/chats/send.php', body: {'chat_id': threadId, 'text': text});
    final messages = await _messages(threadId);
    final chat = await client.get('/chats/get.php?id=$threadId') as Map<String, dynamic>;
    return ChatThread(
      id: threadId,
      rideStatusId: chat['ride_status_id'] as String,
      participantIds: (chat['participant_ids'] as List)
          .map((e) => e.toString())
          .toList(),
      messages: messages,
      rideState: _rideState(chat['ride_state']),
    );
  }

  @override
  Future<int> unreadCount(String userId) async {
    final data = await client.get('/chats/unread.php') as Map<String, dynamic>;
    return data['unread'] as int? ?? 0;
  }

  @override
  Future<void> markRead(String threadId, String userId) async {
    await client.post('/chats/read.php', body: {'chat_id': threadId});
  }
}
