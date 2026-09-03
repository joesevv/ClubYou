import '../class_model.dart';
import '../models/member.dart';
import '../models/message.dart';
import '../models/user.dart';

/// `GET /health`.
class HealthInfo {
  final bool ok;

  /// True when the server accepts `POST /auth/dev`, i.e. the developer sign-in
  /// card should be offered.
  final bool devLogin;
  final String version;

  const HealthInfo({
    required this.ok,
    required this.devLogin,
    required this.version,
  });

  factory HealthInfo.fromJson(Map<String, dynamic> json) => HealthInfo(
    ok: json['ok'] as bool? ?? false,
    devLogin: json['devLogin'] as bool? ?? false,
    version: json['version'] as String? ?? 'unknown',
  );
}

/// `POST /auth/google` and `POST /auth/dev`.
class AuthResult {
  final String token;
  final User user;

  const AuthResult({required this.token, required this.user});

  factory AuthResult.fromJson(Map<String, dynamic> json) => AuthResult(
    token: json['token'] as String,
    user: User.fromJson((json['user'] as Map).cast<String, dynamic>()),
  );
}

/// `GET /classes/:id/messages`.
class MessagePage {
  /// Top-level messages, newest first, each with its `replies`.
  final List<Message> messages;
  final bool hasMore;

  const MessagePage({required this.messages, required this.hasMore});

  factory MessagePage.fromJson(Map<String, dynamic> json) => MessagePage(
    messages: (json['messages'] as List)
        .map((Object? e) => Message.fromJson((e as Map).cast<String, dynamic>()))
        .toList(),
    hasMore: json['hasMore'] as bool? ?? false,
  );
}

/// `PUT /messages/:id/vote`.
class VoteResult {
  final String messageId;
  final int upvotes;
  final int downvotes;
  final int score;
  final int myVote;

  const VoteResult({
    required this.messageId,
    required this.upvotes,
    required this.downvotes,
    required this.score,
    required this.myVote,
  });

  factory VoteResult.fromJson(Map<String, dynamic> json) => VoteResult(
    messageId: json['messageId'] as String,
    upvotes: (json['upvotes'] as num).toInt(),
    downvotes: (json['downvotes'] as num).toInt(),
    score: (json['score'] as num).toInt(),
    myVote: (json['myVote'] as num).toInt(),
  );
}

/// Any non-2xx response, carrying the contract's error envelope
/// `{"error":{"code","message"}}`.
class ApiException implements Exception {
  /// VALIDATION, UNAUTHORIZED, FORBIDDEN, CHAT_REACT_ONLY, NOT_FOUND,
  /// INVALID_JOIN_CODE, ALREADY_MEMBER, RATE_LIMITED, GOOGLE_NOT_CONFIGURED,
  /// INTERNAL — or NETWORK when the request never reached the server.
  final String code;
  final int status;
  final String message;

  ApiException(this.code, this.status, this.message);

  /// The request never got a response (server down, wrong base URL, cleartext
  /// blocked). Status 0.
  bool get isNetworkFailure => code == 'NETWORK';

  @override
  String toString() => message.isEmpty ? '$code ($status)' : message;
}

/// One method per contract route. Screens only ever talk to this.
abstract class ClassChatApi {
  Future<HealthInfo> health();

  Future<AuthResult> authGoogle(String idToken);
  Future<AuthResult> authDev({
    required String email,
    required String name,
    required String role,
  });
  Future<void> logout();
  Future<User> me();

  Future<List<ClassModel>> listClasses();
  Future<ClassModel> createClass({
    required String name,
    String? section,
    String? description,
    String? color,
  });
  Future<ClassModel> joinClass(String code);
  Future<ClassModel> getClass(String classId);
  Future<ClassModel> updateClass(
    String classId, {
    String? chatMode,
    String? name,
    String? section,
    String? description,
    String? color,
  });
  Future<ClassModel> rotateJoinCode(String classId);
  Future<List<Member>> listMembers(String classId);

  Future<MessagePage> listMessages(
    String classId, {
    int limit = 50,
    DateTime? before,
  });
  Future<Message> postMessage(
    String classId, {
    required String body,
    String? parentId,
    String? kind,
  });
  Future<void> deleteMessage(String messageId);
  Future<VoteResult> vote(String messageId, int value);

  /// The bearer token used on every authenticated call. Set right after
  /// sign-in, cleared on sign-out.
  set token(String? value);
}
