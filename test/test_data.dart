import 'package:clubyou/class_model.dart';
import 'package:clubyou/models/member.dart';
import 'package:clubyou/models/message.dart';
import 'package:clubyou/models/user.dart';

/// Shared builders for the widget tests. Every `pictureUrl` defaults to null on
/// purpose: a NetworkImage in a widget test fails its HTTP request and the
/// resulting FlutterError fails the test.

User user({
  String id = 'u1',
  String name = 'Ms. Rivera',
  String email = 'teacher@example.com',
  String role = 'teacher',
}) => User(
  id: id,
  email: email,
  name: name,
  pictureUrl: null,
  role: role,
);

ClassModel classRoom({
  String id = 'c1',
  String name = 'Algebra II',
  String section = 'Period 3',
  String color = '#1A73E8',
  String ownerName = 'Ms. Rivera',
  String chatMode = 'open',
  int memberCount = 24,
  String? myRole = 'teacher',
  String? joinCode = 'ABCD1234',
}) => ClassModel(
  id: id,
  name: name,
  section: section,
  description: null,
  color: color,
  ownerId: 'u1',
  ownerName: ownerName,
  chatMode: chatMode,
  memberCount: memberCount,
  myRole: myRole,
  joinCode: joinCode,
  createdAt: DateTime.utc(2026, 1, 5, 12),
);

Member member({
  String id = 'm1',
  String name = 'Alex Chen',
  String roleInClass = 'student',
  String? email,
}) => Member(
  id: id,
  name: name,
  pictureUrl: null,
  roleInClass: roleInClass,
  joinedAt: DateTime.utc(2026, 1, 6, 9),
  email: email,
);

Message message({
  String id = 'msg1',
  String classId = 'c1',
  String? parentId,
  String kind = 'message',
  String body = 'Hello class',
  String authorId = 'u2',
  String authorName = 'Alex Chen',
  String authorRole = 'student',
  int upvotes = 0,
  int downvotes = 0,
  int myVote = 0,
  DateTime? createdAt,
  DateTime? deletedAt,
  List<Message> replies = const <Message>[],
}) => Message(
  id: id,
  classId: classId,
  parentId: parentId,
  kind: kind,
  body: body,
  createdAt: createdAt ?? DateTime.utc(2026, 1, 7, 10),
  deletedAt: deletedAt,
  author: MessageAuthor(
    id: authorId,
    name: authorName,
    pictureUrl: null,
    roleInClass: authorRole,
  ),
  upvotes: upvotes,
  downvotes: downvotes,
  score: upvotes - downvotes,
  myVote: myVote,
  replies: replies,
);
