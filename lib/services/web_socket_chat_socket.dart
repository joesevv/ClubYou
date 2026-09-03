import 'dart:async';
import 'dart:convert';

import 'package:web_socket_channel/web_socket_channel.dart';

import '../config/app_config.dart';
import '../models/chat_event.dart';
import 'chat_socket.dart';

/// Real `/ws` client.
///
/// Behaviour that matters:
///  * `{"type":"auth"}` is always the FIRST frame (the server closes with 4001
///    if it does not arrive within 5 s).
///  * While a connection is *intended* (connect() called, close() not), a drop
///    schedules a reconnect with 1 s → 30 s backoff.
///  * After a reconnect the auth frame is re-sent and every class that was
///    subscribed before the drop is re-subscribed, so screens never have to
///    notice.
class WebSocketChatSocket implements ChatSocket {
  static const Duration _minBackoff = Duration(seconds: 1);
  static const Duration _maxBackoff = Duration(seconds: 30);

  final String url;

  /// Injectable so tests (and desktop) can swap the transport.
  final WebSocketChannel Function(Uri url) _connector;

  final StreamController<ChatEvent> _events =
      StreamController<ChatEvent>.broadcast();
  final Set<String> _subscriptions = <String>{};

  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _incoming;
  String? _token;
  bool _intended = false;
  bool _connecting = false;
  Duration _backoff = _minBackoff;
  Timer? _retry;

  WebSocketChatSocket({
    String? url,
    WebSocketChannel Function(Uri url)? connector,
  }) : url = url ?? kWebSocketUrl,
       _connector = connector ?? WebSocketChannel.connect;

  @override
  Stream<ChatEvent> get events => _events.stream;

  @override
  Future<void> connect(String token) async {
    if (_intended && _token == token && _channel != null) {
      return;
    }
    _token = token;
    _intended = true;
    await _open();
  }

  @override
  void subscribe(String classId) {
    if (_subscriptions.add(classId)) {
      _send(<String, dynamic>{'type': 'subscribe', 'classId': classId});
    }
  }

  @override
  void unsubscribe(String classId) {
    if (_subscriptions.remove(classId)) {
      _send(<String, dynamic>{'type': 'unsubscribe', 'classId': classId});
    }
  }

  @override
  Future<void> close() async {
    _intended = false;
    _retry?.cancel();
    _retry = null;
    _subscriptions.clear();
    await _teardown();
    await _events.close();
  }

  // ---------------------------------------------------------------- internals

  Future<void> _open() async {
    if (_connecting || !_intended) {
      return;
    }
    _connecting = true;
    await _teardown();
    try {
      final WebSocketChannel channel = _connector(Uri.parse(url));
      _channel = channel;
      _incoming = channel.stream.listen(
        _onFrame,
        onError: (Object _) => _scheduleReconnect(),
        onDone: _scheduleReconnect,
        cancelOnError: true,
      );
      // MUST be first on the wire.
      _send(<String, dynamic>{'type': 'auth', 'token': _token});
      for (final String classId in _subscriptions) {
        _send(<String, dynamic>{'type': 'subscribe', 'classId': classId});
      }
      _backoff = _minBackoff;
    } catch (_) {
      _scheduleReconnect();
    } finally {
      _connecting = false;
    }
  }

  void _onFrame(dynamic raw) {
    if (raw is! String) {
      return;
    }
    late final Map<String, dynamic> json;
    try {
      json = (jsonDecode(raw) as Map).cast<String, dynamic>();
    } catch (_) {
      return;
    }
    final ChatEvent? event = ChatEvent.tryParse(json);
    if (event != null && !_events.isClosed) {
      _events.add(event);
    }
  }

  void _send(Map<String, dynamic> frame) {
    final WebSocketChannel? channel = _channel;
    if (channel == null) {
      return;
    }
    try {
      channel.sink.add(jsonEncode(frame));
    } catch (_) {
      _scheduleReconnect();
    }
  }

  void _scheduleReconnect() {
    if (!_intended || _retry != null) {
      return;
    }
    final Duration wait = _backoff;
    _backoff = Duration(
      milliseconds: (_backoff.inMilliseconds * 2).clamp(
        _minBackoff.inMilliseconds,
        _maxBackoff.inMilliseconds,
      ),
    );
    _retry = Timer(wait, () {
      _retry = null;
      _open();
    });
  }

  Future<void> _teardown() async {
    final StreamSubscription<dynamic>? incoming = _incoming;
    final WebSocketChannel? channel = _channel;
    _incoming = null;
    _channel = null;
    await incoming?.cancel();
    try {
      await channel?.sink.close();
    } catch (_) {
      // Already gone.
    }
  }
}
