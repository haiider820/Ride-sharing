import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:web_socket_channel/io.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'api_certificate.dart';

/// Public socket address, e.g. `wss://172.104.170.56:8446/ws`.
///
/// Empty means "derive it from API_BASE_URL" (see [wsEndpointFromApi]), and
/// an empty API_BASE_URL means the demo build has no realtime socket at all.
const wsBaseUrl = String.fromEnvironment('WS_BASE_URL', defaultValue: '');

/// `https://host:8446/api` -> `wss://host:8446/ws`.
String wsEndpointFromApi(String apiBaseUrl) {
  if (wsBaseUrl.isNotEmpty) return wsBaseUrl;
  if (apiBaseUrl.isEmpty) return '';
  final uri = Uri.tryParse(apiBaseUrl);
  if (uri == null || uri.host.isEmpty) return '';
  var path = uri.path;
  if (path.endsWith('/')) path = path.substring(0, path.length - 1);
  if (path.endsWith('/api')) path = path.substring(0, path.length - 4);
  return uri
      .replace(
        scheme: uri.scheme == 'https' ? 'wss' : 'ws',
        path: '$path/ws',
        query: null,
        fragment: null,
      )
      .toString();
}

/// One server push: `{"topic":"ride:12","id":42,"type":"request.accepted",
/// "data":{...}}`.
class WsEvent {
  const WsEvent({
    required this.topic,
    required this.type,
    required this.data,
    this.id,
  });

  final String topic;
  final String type;
  final Map<String, dynamic> data;
  final int? id;

  static WsEvent? tryParse(Object? raw) {
    if (raw is! String) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      final type = decoded['type'];
      if (type is! String || type.isEmpty) return null;
      final topic = decoded['topic'];
      final data = decoded['data'];
      final id = decoded['id'];
      return WsEvent(
        topic: topic is String ? topic : '',
        type: type,
        data: data is Map<String, dynamic> ? data : const {},
        id: id is int ? id : null,
      );
    } catch (_) {
      return null; // A malformed frame is ignored, never fatal.
    }
  }
}

/// Fire-and-forget WebSocket client with reconnect/backoff.
///
/// It only carries change notifications; the HTTP providers remain the
/// source of truth. On every event the home shell asks the matching
/// notifier to refresh quietly, so the poll could be the only fallback and
/// the UI never shows a loading state because of realtime.
class WsClient {
  WsClient({
    required this.endpoint,
    required this.tokenProvider,
    required this.onEvent,
    this.onConnectionChanged,
  });

  final String endpoint;

  /// Read fresh on every reconnect: the API access token is short-lived.
  final Future<String?> Function() tokenProvider;
  final void Function(WsEvent event) onEvent;
  final void Function(bool connected)? onConnectionChanged;

  final Set<String> _topics = <String>{};
  final HttpClient _http = pinnedIoHttpClient();
  final List<int> _backoffSeconds = const [1, 2, 4, 8, 16, 30, 60, 120, 300];

  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _subscription;
  Timer? _retry;
  bool _disposed = false;
  bool _connecting = false;
  bool _connected = false;
  int _attempt = 0;

  bool get connected => _connected;

  Future<void> connect() async {
    if (_disposed || _connecting || _channel != null || endpoint.isEmpty) {
      return;
    }
    _connecting = true;
    try {
      final token = await tokenProvider();
      if (token == null || token.isEmpty) {
        _scheduleRetry();
        return;
      }
      final uri = Uri.parse(endpoint);
      final channel = IOWebSocketChannel.connect(
        uri,
        // A header, never ?token=: query strings end up in access logs.
        headers: {'Authorization': 'Bearer $token'},
        customClient: _http,
        pingInterval: const Duration(seconds: 30),
      );
      await channel.ready;
      if (_disposed) {
        await channel.sink.close();
        return;
      }
      _channel = channel;
      _attempt = 0;
      _setConnected(true);
      for (final topic in _topics) {
        _send({'subscribe': topic});
      }
      _subscription = channel.stream.listen(
        (message) {
          final event = WsEvent.tryParse(message);
          if (event != null) onEvent(event);
        },
        onDone: _drop,
        onError: (_) => _drop(),
        cancelOnError: false,
      );
    } catch (_) {
      // Server down or certificate mismatch: retry quietly, the poll keeps
      // the app current in the meantime.
      _scheduleRetry();
    } finally {
      _connecting = false;
    }
  }

  void subscribe(String topic) {
    if (!_topics.add(topic)) return;
    if (_channel != null) _send({'subscribe': topic});
  }

  void unsubscribe(String topic) {
    if (!_topics.remove(topic)) return;
    if (_channel != null) _send({'unsubscribe': topic});
  }

  void _send(Map<String, dynamic> message) {
    try {
      _channel?.sink.add(jsonEncode(message));
    } catch (_) {
      // The stream's onDone/onError schedules the reconnect.
    }
  }

  void _drop() {
    if (_channel == null) return;
    _subscription?.cancel();
    _subscription = null;
    _channel = null;
    _setConnected(false);
    _scheduleRetry();
  }

  void _scheduleRetry() {
    if (_disposed || endpoint.isEmpty) return;
    _retry?.cancel();
    final wait = _backoffSeconds[_attempt.clamp(0, _backoffSeconds.length - 1)];
    if (_attempt < _backoffSeconds.length - 1) _attempt++;
    _retry = Timer(Duration(seconds: wait), connect);
  }

  void _setConnected(bool value) {
    if (_connected == value) return;
    _connected = value;
    onConnectionChanged?.call(value);
  }

  void dispose() {
    _disposed = true;
    _retry?.cancel();
    _subscription?.cancel();
    _subscription = null;
    try {
      _channel?.sink.close();
    } catch (_) {
      // Already closed.
    }
    _channel = null;
    _http.close(force: true);
  }
}
