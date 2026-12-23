import 'package:co_ride/core/ws_client.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('wsEndpointFromApi', () {
    test('maps the API base URL to /ws on the same host and port', () {
      expect(
        wsEndpointFromApi('https://172.104.170.56:8446/api'),
        'wss://172.104.170.56:8446/ws',
      );
      expect(
        wsEndpointFromApi('https://172.104.170.56:8446/api/'),
        'wss://172.104.170.56:8446/ws',
      );
    });

    test('keeps plain http as ws (local dev server)', () {
      expect(
        wsEndpointFromApi('http://10.0.2.2:8020'),
        'ws://10.0.2.2:8020/ws',
      );
    });

    test('no URL means no socket (demo mode)', () {
      expect(wsEndpointFromApi(''), '');
      expect(wsEndpointFromApi('not a url'), '');
    });
  });

  group('WsEvent.tryParse', () {
    test('parses a server event', () {
      final event = WsEvent.tryParse(
        '{"topic":"ride:12","id":42,"type":"request.accepted","data":{"chat_id":7}}',
      );
      expect(event, isNotNull);
      expect(event!.topic, 'ride:12');
      expect(event.id, 42);
      expect(event.type, 'request.accepted');
      expect(event.data['chat_id'], 7);
    });

    test('defaults missing topic and data', () {
      final event = WsEvent.tryParse('{"type":"pong"}');
      expect(event!.topic, '');
      expect(event.data, isEmpty);
      expect(event.id, isNull);
    });

    test('ignores malformed frames instead of throwing', () {
      expect(WsEvent.tryParse('not json'), isNull);
      expect(WsEvent.tryParse('{"no":"type"}'), isNull);
      expect(WsEvent.tryParse('[1,2,3]'), isNull);
      expect(WsEvent.tryParse(42), isNull);
    });
  });
}
