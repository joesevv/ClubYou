import 'package:clubyou/config/app_config.dart';
import 'package:clubyou/services/chat_socket.dart';
import 'package:clubyou/services/google_auth_service.dart';
import 'package:clubyou/services/http_class_chat_api.dart';
import 'package:clubyou/services/locator.dart';
import 'package:clubyou/services/web_socket_chat_socket.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Services defaults', () {
    test('point at the real implementations', () {
      expect(Services.auth, isA<GoogleAuthService>());
      expect(Services.api, isA<HttpClassChatApi>());
      expect(Services.session, isNull);
      expect(Services.hasSocket, isFalse);
    });

    test('socketFactory builds a real WebSocketChatSocket', () {
      final ChatSocket socket = Services.socketFactory();
      expect(socket, isA<WebSocketChatSocket>());
      expect((socket as WebSocketChatSocket).url, kWebSocketUrl);
    });
  });

  group('WebSocket URL derivation', () {
    test('http becomes ws and gains /ws', () {
      expect(
        webSocketUrlFrom('http://10.0.2.2:8080'),
        'ws://10.0.2.2:8080/ws',
      );
    });

    test('https becomes wss', () {
      expect(
        webSocketUrlFrom('https://classchat.example.com'),
        'wss://classchat.example.com/ws',
      );
    });

    test('a trailing slash does not double up', () {
      expect(
        webSocketUrlFrom('http://127.0.0.1:8080/'),
        'ws://127.0.0.1:8080/ws',
      );
    });

    test('a path prefix is preserved', () {
      expect(
        webSocketUrlFrom('https://example.com/api'),
        'wss://example.com/api/ws',
      );
    });

    test('the default build points at the emulator host alias', () {
      expect(kApiBaseUrl, 'http://10.0.2.2:8080');
      expect(kWebSocketUrl, 'ws://10.0.2.2:8080/ws');
    });
  });

  test('the class palette has the eight offered colours', () {
    expect(kClassPalette, hasLength(8));
    for (final String hex in kClassPalette) {
      expect(hex, matches(RegExp(r'^#[0-9A-F]{6}$')));
    }
  });
}
