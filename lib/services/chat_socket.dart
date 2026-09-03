import '../models/chat_event.dart';

/// The realtime half of the API. One socket is shared by the whole app session
/// (see `Services.socket`); screens subscribe to the classes they display.
abstract class ChatSocket {
  /// Broadcast stream of everything the server pushes. Survives reconnects.
  Stream<ChatEvent> get events;

  /// Opens the connection and sends `{"type":"auth"}` as the FIRST frame. Safe
  /// to call more than once; later calls with the same token are no-ops.
  Future<void> connect(String token);

  void subscribe(String classId);

  void unsubscribe(String classId);

  /// Closes for good and stops reconnecting.
  Future<void> close();
}
