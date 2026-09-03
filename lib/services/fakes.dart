import 'dart:async';

import '../models/chat_event.dart';
import '../class_model.dart';
import '../models/member.dart';
import '../models/message.dart';
import '../models/user.dart';
import 'auth_service.dart';
import 'chat_socket.dart';
import 'class_chat_api.dart';

/// Hand-written stand-ins for the real services. They ship in `lib/` (not
/// `test/`) so widget tests, the integration pass and a demo build can all
/// point [Services] at the same thing.
///
/// [FakeClassChatApi] keeps real in-memory state and enforces the same rules
/// the server does — react-only chat, teacher-only announcements, no
/// reply-to-reply — so a widget test that gets past it means something.
class FakeClassChatApi implements ClassChatApi {
  bool ok;
  bool devLogin;
  String version;

  /// Set to make [health] fail the way an unreachable server does.
  ApiException? healthFailure;

  /// Set to make [authGoogle] fail the way a client-ID mismatch (401) or an
  /// unconfigured server (503) does.
  ApiException? authGoogleFailure;

  /// Set to make [listClasses] fail, for the home screen's error state.
  /// Cleared by the first failed call, so a Retry then succeeds.
  ApiException? listClassesFailure;

  User? currentUser;
  String? lastToken;

  final List<ClassModel> classes;
  final Map<String, List<Member>> membersByClass;

  /// Top-level messages per class, newest first, each carrying its replies.
  final Map<String, List<Message>> messagesByClass;

  /// Every route touched, in order — e.g. `POST /classes/c1/messages`.
  final List<String> calls = <String>[];

  /// The body of the last `postMessage`, for assertions.
  Map<String, dynamic>? lastPostedMessage;

  /// The ID token handed to the last [authGoogle] call.
  String? lastGoogleIdToken;

  bool loggedOut = false;
  int _seq = 0;

  FakeClassChatApi({
    this.ok = true,
    this.devLogin = true,
    this.version = 'fake-1.0.0',
    this.currentUser,
    List<ClassModel>? classes,
    Map<String, List<Member>>? membersByClass,
    Map<String, List<Message>>? messagesByClass,
  }) : classes = classes ?? <ClassModel>[],
       membersByClass = membersByClass ?? <String, List<Member>>{},
       messagesByClass = messagesByClass ?? <String, List<Message>>{};

  @override
  set token(String? value) => lastToken = value;

  String _nextId(String prefix) => '$prefix-${++_seq}';

  ClassModel _requireClass(String classId) {
    for (final ClassModel c in classes) {
      if (c.id == classId) {
        return c;
      }
    }
    throw ApiException('NOT_FOUND', 404, 'No such class.');
  }

  void _replaceClass(ClassModel updated) {
    final int index = classes.indexWhere((ClassModel c) => c.id == updated.id);
    if (index >= 0) {
      classes[index] = updated;
    } else {
      classes.add(updated);
    }
  }

  // ------------------------------------------------------------------ routes

  @override
  Future<HealthInfo> health() async {
    calls.add('GET /health');
    final ApiException? failure = healthFailure;
    if (failure != null) {
      throw failure;
    }
    return HealthInfo(ok: ok, devLogin: devLogin, version: version);
  }

  @override
  Future<AuthResult> authGoogle(String idToken) async {
    calls.add('POST /auth/google');
    lastGoogleIdToken = idToken;
    final ApiException? failure = authGoogleFailure;
    if (failure != null) {
      throw failure;
    }
    final User user =
        currentUser ??
        User(
          id: _nextId('u'),
          email: 'google@example.com',
          name: 'Google User',
          pictureUrl: null,
          role: 'student',
        );
    currentUser = user;
    return AuthResult(token: 'fake-token', user: user);
  }

  @override
  Future<AuthResult> authDev({
    required String email,
    required String name,
    required String role,
  }) async {
    calls.add('POST /auth/dev');
    if (!devLogin) {
      throw ApiException('NOT_FOUND', 404, 'Developer login is disabled.');
    }
    final User user = User(
      id: _nextId('u'),
      email: email,
      name: name,
      pictureUrl: null,
      role: role,
    );
    currentUser = user;
    return AuthResult(token: 'fake-token', user: user);
  }

  @override
  Future<void> logout() async {
    calls.add('POST /auth/logout');
    loggedOut = true;
  }

  @override
  Future<User> me() async {
    calls.add('GET /me');
    final User? user = currentUser;
    if (user == null) {
      throw ApiException('UNAUTHORIZED', 401, 'Not signed in.');
    }
    return user;
  }

  @override
  Future<List<ClassModel>> listClasses() async {
    calls.add('GET /classes');
    final ApiException? failure = listClassesFailure;
    if (failure != null) {
      listClassesFailure = null;
      throw failure;
    }
    return List<ClassModel>.of(classes);
  }

  @override
  Future<ClassModel> createClass({
    required String name,
    String? section,
    String? description,
    String? color,
  }) async {
    calls.add('POST /classes');
    final User? user = currentUser;
    if (user == null || !user.isTeacher) {
      throw ApiException('FORBIDDEN', 403, 'Only teachers can create classes.');
    }
    final ClassModel created = ClassModel(
      id: _nextId('c'),
      name: name,
      section: section ?? '',
      description: description,
      color: color ?? '#1A73E8',
      ownerId: user.id,
      ownerName: user.name,
      chatMode: 'open',
      memberCount: 1,
      myRole: 'teacher',
      joinCode: 'FAKE${_seq.toString().padLeft(4, '0')}',
      createdAt: DateTime.now().toUtc(),
    );
    classes.add(created);
    return created;
  }

  @override
  Future<ClassModel> joinClass(String code) async {
    calls.add('POST /classes/join');
    for (final ClassModel c in classes) {
      if (c.joinCode == code) {
        throw ApiException('ALREADY_MEMBER', 409, 'You are already a member.');
      }
    }
    final ClassModel joined = ClassModel(
      id: _nextId('c'),
      name: 'Joined Class',
      section: 'Period 1',
      description: null,
      color: '#188038',
      ownerId: 'owner',
      ownerName: 'Ms. Rivera',
      chatMode: 'open',
      memberCount: 2,
      myRole: 'student',
      joinCode: null,
      createdAt: DateTime.now().toUtc(),
    );
    classes.add(joined);
    return joined;
  }

  @override
  Future<ClassModel> getClass(String classId) async {
    calls.add('GET /classes/$classId');
    return _requireClass(classId);
  }

  @override
  Future<ClassModel> updateClass(
    String classId, {
    String? chatMode,
    String? name,
    String? section,
    String? description,
    String? color,
  }) async {
    calls.add('PATCH /classes/$classId');
    final ClassModel existing = _requireClass(classId);
    if (!existing.isTeacher) {
      throw ApiException('FORBIDDEN', 403, 'Teachers only.');
    }
    final ClassModel updated = existing.copyWith(
      chatMode: chatMode,
      name: name,
      section: section,
      description: description,
      color: color,
    );
    _replaceClass(updated);
    return updated;
  }

  @override
  Future<ClassModel> rotateJoinCode(String classId) async {
    calls.add('POST /classes/$classId/join-code/rotate');
    final ClassModel existing = _requireClass(classId);
    if (!existing.isTeacher) {
      throw ApiException('FORBIDDEN', 403, 'Teachers only.');
    }
    final ClassModel updated = existing.copyWith(
      joinCode: 'ROT${(_seq + 1).toString().padLeft(5, '0')}',
    );
    _seq++;
    _replaceClass(updated);
    return updated;
  }

  @override
  Future<List<Member>> listMembers(String classId) async {
    calls.add('GET /classes/$classId/members');
    return List<Member>.of(membersByClass[classId] ?? const <Member>[]);
  }

  @override
  Future<MessagePage> listMessages(
    String classId, {
    int limit = 50,
    DateTime? before,
  }) async {
    calls.add('GET /classes/$classId/messages');
    final List<Message> all = List<Message>.of(
      messagesByClass[classId] ?? const <Message>[],
    );
    final List<Message> page = before == null
        ? all
        : all.where((Message m) => m.createdAt.isBefore(before)).toList();
    final bool hasMore = page.length > limit;
    return MessagePage(
      messages: page.take(limit).toList(),
      hasMore: hasMore,
    );
  }

  @override
  Future<Message> postMessage(
    String classId, {
    required String body,
    String? parentId,
    String? kind,
  }) async {
    calls.add('POST /classes/$classId/messages');
    lastPostedMessage = <String, dynamic>{
      'body': body,
      'parentId': parentId,
      'kind': kind,
    };

    final ClassModel classRoom = _requireClass(classId);
    final bool amTeacher = classRoom.isTeacher;
    if (classRoom.isReactOnly && !amTeacher) {
      throw ApiException(
        'CHAT_REACT_ONLY',
        403,
        'The teacher has limited this class to upvotes and downvotes.',
      );
    }
    final String resolvedKind = kind ?? 'message';
    if (resolvedKind == 'announcement') {
      if (!amTeacher) {
        throw ApiException(
          'FORBIDDEN',
          403,
          'Only teachers can post announcements.',
        );
      }
      if (parentId != null) {
        throw ApiException(
          'VALIDATION',
          400,
          'Announcements cannot be replies.',
        );
      }
    }

    final List<Message> top = messagesByClass.putIfAbsent(
      classId,
      () => <Message>[],
    );
    if (parentId != null) {
      final int parentIndex = top.indexWhere((Message m) => m.id == parentId);
      if (parentIndex < 0) {
        // Either it does not exist or it is itself a reply.
        final bool isReply = top.any(
          (Message m) => m.replies.any((Message r) => r.id == parentId),
        );
        throw isReply
            ? ApiException('VALIDATION', 400, 'Cannot reply to a reply.')
            : ApiException('NOT_FOUND', 404, 'No such message.');
      }
      final Message reply = _build(
        classId: classId,
        body: body,
        parentId: parentId,
        kind: resolvedKind,
        amTeacher: amTeacher,
      );
      top[parentIndex] = top[parentIndex].copyWith(
        replies: <Message>[...top[parentIndex].replies, reply],
      );
      return reply;
    }

    final Message created = _build(
      classId: classId,
      body: body,
      parentId: null,
      kind: resolvedKind,
      amTeacher: amTeacher,
    );
    top.insert(0, created);
    return created;
  }

  Message _build({
    required String classId,
    required String body,
    required String? parentId,
    required String kind,
    required bool amTeacher,
  }) {
    final User? user = currentUser;
    return Message(
      id: _nextId('m'),
      classId: classId,
      parentId: parentId,
      kind: kind,
      body: body,
      createdAt: DateTime.now().toUtc(),
      deletedAt: null,
      author: MessageAuthor(
        id: user?.id ?? 'me',
        name: user?.name ?? 'Me',
        pictureUrl: user?.pictureUrl,
        roleInClass: amTeacher ? 'teacher' : 'student',
      ),
      upvotes: 0,
      downvotes: 0,
      score: 0,
      myVote: 0,
    );
  }

  @override
  Future<void> deleteMessage(String messageId) async {
    calls.add('DELETE /messages/$messageId');
    final DateTime now = DateTime.now().toUtc();
    for (final MapEntry<String, List<Message>> entry
        in messagesByClass.entries) {
      final List<Message> top = entry.value;
      for (int i = 0; i < top.length; i++) {
        if (top[i].id == messageId) {
          top[i] = top[i].copyWith(body: '', deletedAt: now);
          return;
        }
        final int replyIndex = top[i].replies.indexWhere(
          (Message r) => r.id == messageId,
        );
        if (replyIndex >= 0) {
          final List<Message> replies = List<Message>.of(top[i].replies);
          replies[replyIndex] = replies[replyIndex].copyWith(
            body: '',
            deletedAt: now,
          );
          top[i] = top[i].copyWith(replies: replies);
          return;
        }
      }
    }
    throw ApiException('NOT_FOUND', 404, 'No such message.');
  }

  @override
  Future<VoteResult> vote(String messageId, int value) async {
    calls.add('PUT /messages/$messageId/vote');
    for (final MapEntry<String, List<Message>> entry
        in messagesByClass.entries) {
      final List<Message> top = entry.value;
      for (int i = 0; i < top.length; i++) {
        if (top[i].id == messageId) {
          final Message updated = _applyVote(top[i], value);
          top[i] = updated;
          return _voteResult(updated);
        }
        final int replyIndex = top[i].replies.indexWhere(
          (Message r) => r.id == messageId,
        );
        if (replyIndex >= 0) {
          final List<Message> replies = List<Message>.of(top[i].replies);
          final Message updated = _applyVote(replies[replyIndex], value);
          replies[replyIndex] = updated;
          top[i] = top[i].copyWith(replies: replies);
          return _voteResult(updated);
        }
      }
    }
    throw ApiException('NOT_FOUND', 404, 'No such message.');
  }

  Message _applyVote(Message message, int value) {
    int up = message.upvotes;
    int down = message.downvotes;
    if (message.myVote == 1) {
      up--;
    } else if (message.myVote == -1) {
      down--;
    }
    if (value == 1) {
      up++;
    } else if (value == -1) {
      down++;
    }
    return message.copyWith(
      upvotes: up,
      downvotes: down,
      score: up - down,
      myVote: value,
    );
  }

  VoteResult _voteResult(Message message) => VoteResult(
    messageId: message.id,
    upvotes: message.upvotes,
    downvotes: message.downvotes,
    score: message.score,
    myVote: message.myVote,
  );
}

/// Identity without Google. Silent sign-in returns [silentIdToken] (null by
/// default, i.e. "no account on this device").
class FakeAuthService implements AuthService {
  String? silentIdToken;
  String interactiveIdToken;
  bool signedOut = false;

  /// Thrown by [signIn] instead of returning a token — e.g. [AuthCancelled]
  /// for a dismissed account picker, or [AuthUnavailable].
  Object? signInFailure;

  FakeAuthService({
    this.silentIdToken,
    this.interactiveIdToken = 'fake-id-token',
    this.signInFailure,
  });

  @override
  Future<String?> signInSilently() async => silentIdToken;

  @override
  Future<String> signIn() async {
    final Object? failure = signInFailure;
    if (failure != null) {
      throw failure;
    }
    return interactiveIdToken;
  }

  @override
  Future<void> signOut() async => signedOut = true;
}

/// A socket that never touches the network. Tests drive it with [emit].
class FakeChatSocket implements ChatSocket {
  final StreamController<ChatEvent> _controller =
      StreamController<ChatEvent>.broadcast();

  final List<String> subscribed = <String>[];
  final List<String> unsubscribed = <String>[];
  String? connectedWith;
  bool closed = false;

  @override
  Stream<ChatEvent> get events => _controller.stream;

  @override
  Future<void> connect(String token) async => connectedWith = token;

  @override
  void subscribe(String classId) => subscribed.add(classId);

  @override
  void unsubscribe(String classId) => unsubscribed.add(classId);

  @override
  Future<void> close() async {
    closed = true;
    await _controller.close();
  }

  /// Pushes a server frame at whoever is listening.
  void emit(ChatEvent event) {
    if (!_controller.isClosed) {
      _controller.add(event);
    }
  }
}
