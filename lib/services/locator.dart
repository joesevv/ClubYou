import 'auth_service.dart';
import 'chat_socket.dart';
import 'class_chat_api.dart';
import 'google_auth_service.dart';
import 'http_class_chat_api.dart';
import 'session.dart';
import 'web_socket_chat_socket.dart';

/// Central wiring point. Every implementation swap happens here and nowhere
/// else, so the screens never name a concrete service. Tests point these at the
/// fakes in `fakes.dart`.
class Services {
  static AuthService auth = GoogleAuthService();
  static ClassChatApi api = HttpClassChatApi();

  /// Builds the one socket the app session shares. Swapped in tests.
  static ChatSocket Function() socketFactory = () => WebSocketChatSocket();

  /// Null until sign-in succeeds. Never persisted to disk.
  static Session? session;

  static ChatSocket? _socket;

  /// The single socket for this app session, created on first use.
  static ChatSocket get socket => _socket ??= socketFactory();

  /// True once [socket] has been built — lets sign-out tear down without
  /// accidentally opening one.
  static bool get hasSocket => _socket != null;

  /// Drops the session and the live socket. Used by sign-out and by tests.
  static Future<void> clearSession() async {
    final ChatSocket? open = _socket;
    _socket = null;
    session = null;
    api.token = null;
    if (open != null) {
      await open.close();
    }
  }
}
