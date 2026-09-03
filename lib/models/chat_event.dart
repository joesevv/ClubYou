import '../class_model.dart';
import 'member.dart';
import 'message.dart';

/// Everything the server can push down the WebSocket, one subclass per frame
/// type. Sealed so a `switch` over an event is exhaustive.
///
/// Frames the app does not model (notably `pong`) parse to `null` via
/// [ChatEvent.tryParse] and are dropped by the socket rather than surfacing as
/// an event.
sealed class ChatEvent {
  const ChatEvent();

  /// Returns null for frames without a recognised `type`.
  static ChatEvent? tryParse(Map<String, dynamic> json) {
    switch (json['type']) {
      case 'ready':
        return ReadyEvent(userId: json['userId'] as String);
      case 'subscribed':
        return SubscribedEvent(classId: json['classId'] as String);
      case 'error':
        return ChatErrorEvent(
          code: json['code'] as String? ?? 'INTERNAL',
          message: json['message'] as String? ?? '',
        );
      case 'message.created':
        return MessageCreatedEvent(
          classId: json['classId'] as String,
          message: Message.fromJson(
            (json['message'] as Map).cast<String, dynamic>(),
          ),
        );
      case 'message.deleted':
        return MessageDeletedEvent(
          classId: json['classId'] as String,
          messageId: json['messageId'] as String,
        );
      case 'vote.updated':
        return VoteUpdatedEvent(
          classId: json['classId'] as String,
          messageId: json['messageId'] as String,
          upvotes: (json['upvotes'] as num).toInt(),
          downvotes: (json['downvotes'] as num).toInt(),
          score: (json['score'] as num).toInt(),
        );
      case 'class.updated':
        return ClassUpdatedEvent(
          classId: json['classId'] as String,
          classRoom: ClassModel.fromJson(
            (json['class'] as Map).cast<String, dynamic>(),
          ),
        );
      case 'member.joined':
        return MemberJoinedEvent(
          classId: json['classId'] as String,
          member: Member.fromJson(
            (json['member'] as Map).cast<String, dynamic>(),
          ),
        );
      default:
        return null;
    }
  }
}

/// The auth frame was accepted.
class ReadyEvent extends ChatEvent {
  final String userId;
  const ReadyEvent({required this.userId});
}

class SubscribedEvent extends ChatEvent {
  final String classId;
  const SubscribedEvent({required this.classId});
}

/// A server-side error frame. Uses the same codes as the REST API.
class ChatErrorEvent extends ChatEvent {
  final String code;
  final String message;
  const ChatErrorEvent({required this.code, required this.message});
}

class MessageCreatedEvent extends ChatEvent {
  final String classId;
  final Message message;
  const MessageCreatedEvent({required this.classId, required this.message});
}

class MessageDeletedEvent extends ChatEvent {
  final String classId;
  final String messageId;
  const MessageDeletedEvent({required this.classId, required this.messageId});
}

class VoteUpdatedEvent extends ChatEvent {
  final String classId;
  final String messageId;
  final int upvotes;
  final int downvotes;
  final int score;
  const VoteUpdatedEvent({
    required this.classId,
    required this.messageId,
    required this.upvotes,
    required this.downvotes,
    required this.score,
  });
}

/// Carries a Class WITHOUT `joinCode` / `myRole` — fold it in with
/// [ClassModel.applyUpdate].
class ClassUpdatedEvent extends ChatEvent {
  final String classId;
  final ClassModel classRoom;
  const ClassUpdatedEvent({required this.classId, required this.classRoom});
}

/// Carries a Member WITHOUT `email`.
class MemberJoinedEvent extends ChatEvent {
  final String classId;
  final Member member;
  const MemberJoinedEvent({required this.classId, required this.member});
}
