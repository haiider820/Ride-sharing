import '../core/validation.dart';
import '../models/models.dart';
import 'api_client.dart';
import 'api_mappers.dart';
import 'repositories.dart';
import 'session_store.dart';

/// API-backed repositories: the real path. They talk to the FastAPI
/// backend (see backend/) and implement the same interfaces as the demo
/// repositories, so no screen changes when switching backends.

class ApiAuthRepository implements AuthRepository {
  ApiAuthRepository(this.client, this.session);

  final ApiClient client;
  final SessionStore session;

  @override
  Future<void> sendOtp(String phone) async {
    final normalised = normalisePkPhone(phone);
    if (normalised == null) {
      throw StateError('Enter a valid Pakistani mobile number.');
    }
    await client.post('/auth/request-otp', body: {'phone': normalised}, auth: false);
  }

  @override
  Future<AppUser> verifyOtp(String phone, String code) async {
    final normalised = normalisePkPhone(phone);
    if (normalised == null) {
      throw StateError('Enter a valid Pakistani mobile number.');
    }
    if (!isValidOtp(code)) throw StateError('Enter the 6-digit code.');
    final data = await client.post(
      '/auth/verify-otp',
      body: {'phone': normalised, 'code': code},
      auth: false,
    ) as Map<String, dynamic>;
    await session.saveApiTokens(
      accessToken: data['access_token'] as String,
      refreshToken: data['refresh_token'] as String,
    );
    final user = userFromJson(data['user'] as Map<String, dynamic>);
    await session.saveSession(
      userId: user.id,
      token: data['access_token'] as String,
    );
    return user;
  }

  @override
  Future<AppUser?> currentUser() async {
    final token = await session.readAccessToken();
    if (token == null) return null;
    try {
      final data = await client.get('/auth/me');
      return userFromJson(data as Map<String, dynamic>);
    } on ApiException {
      return null;
    }
  }

  @override
  Future<void> signOut() async => session.clear();

  @override
  Future<AppUser> updateProfile(AppUser user) async {
    final data = await client.patch('/auth/me/profile', body: {
      'name': user.name,
      'photo_url': user.photoUrl,
      'city': user.city,
      'bio': user.bio,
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
    final data = await client.get('/feed', query: query) as List;
    return data
        .map((e) => statusFromJson(e as Map<String, dynamic>).status)
        .toList();
  }

  @override
  Future<RideStatus?> getStatus(String id) async {
    try {
      final data = await client.get('/statuses/$id');
      return statusFromJson(data as Map<String, dynamic>).status;
    } on ApiException catch (e) {
      if (e.statusCode == 404) return null;
      rethrow;
    }
  }

  @override
  Future<RideStatus> postStatus(RideStatus draft) async {
    final data = await client.post('/statuses', body: statusToJson(draft));
    return statusFromJson(data as Map<String, dynamic>).status;
  }

  @override
  Future<RideStatus> updateStatus(RideStatus status) async {
    final data =
        await client.patch('/statuses/${status.id}', body: statusToJson(status));
    return statusFromJson(data as Map<String, dynamic>).status;
  }

  @override
  Future<void> cancelStatus(String id, String userId) async {
    await client.delete('/statuses/$id');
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
  }) async {
    final data = await client.post(
      '/statuses/$rideStatusId/requests',
      body: requestToJson(
        message: message,
        requestType: requestType,
        packageDescription: packageDescription,
        packageSize: packageSize,
        packageWeightKg: packageWeightKg,
        dropOffContact: dropOffContact,
        contentsDeclared: requestType == RequestType.package,
      ),
    );
    return requestFromJson(data as Map<String, dynamic>).request;
  }

  @override
  Future<List<RideRequest>> incomingRequests(String userId) async {
    final data = await client.get('/requests/incoming') as List;
    return data
        .map((e) => requestFromJson(e as Map<String, dynamic>).request)
        .toList();
  }

  @override
  Future<List<RideRequest>> sentRequests(String userId) async {
    final data = await client.get('/requests/sent') as List;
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
      '/requests/$requestId/${accept ? 'accept' : 'decline'}',
    );
    return requestFromJson(data as Map<String, dynamic>).request;
  }

  @override
  Future<AppUser?> getUser(String id) async {
    try {
      final data = await client.get('/users/$id');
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
    final data = await client.post('/reviews', body: {
      'ride_status_id': review.rideStatusId,
      'to_user_id': review.toUserId,
      'rating': review.rating,
      'comment': review.comment,
    });
    return reviewFromJson(data as Map<String, dynamic>);
  }

  @override
  Future<List<Review>> reviewsForUser(String userId) async {
    final data = await client.get('/users/$userId/reviews') as List;
    return data
        .map((e) => reviewFromJson(e as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<void> reportUser(Report report) async {
    await client.post('/reports', body: {
      'reported_user_id': report.reportedUserId,
      'ride_status_id': report.rideStatusId,
      'reason': report.reason.name,
      'details': report.details,
      'block': false,
    });
  }

  @override
  Future<void> blockUser(String blockerId, String blockedId) async {
    await client.post('/blocks', body: {'blocked_id': blockedId});
  }

  @override
  Future<void> unblockUser(String blockerId, String blockedId) async {
    await client.delete('/blocks/$blockedId');
  }

  @override
  Future<Set<String>> blockedBy(String userId) async {
    final data = await client.get('/me/blocked') as List;
    return data.map((e) => e.toString()).toSet();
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
    final data = await client.get('/chats') as List;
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
      ));
    }
    return threads;
  }

  Future<List<ChatMessage>> _messages(String chatId) async {
    final data = await client.get('/chats/$chatId/messages') as List;
    return data
        .map((e) => messageFromJson(e as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<ChatThread> sendMessage({
    required String threadId,
    required String senderId,
    required String text,
  }) async {
    await client.post('/chats/$threadId/messages', body: {'text': text});
    final messages = await _messages(threadId);
    final chat = await client.get('/chats/$threadId') as Map<String, dynamic>;
    return ChatThread(
      id: threadId,
      rideStatusId: chat['ride_status_id'] as String,
      participantIds: (chat['participant_ids'] as List)
          .map((e) => e.toString())
          .toList(),
      messages: messages,
    );
  }
}
