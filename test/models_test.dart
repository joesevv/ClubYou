import 'package:clubyou/models/chat_event.dart';
import 'package:clubyou/class_model.dart';
import 'package:clubyou/models/member.dart';
import 'package:clubyou/models/message.dart';
import 'package:clubyou/models/user.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _messageJson({
  String id = 'm1',
  String? parentId,
  String kind = 'message',
  List<Map<String, dynamic>>? replies,
  String? deletedAt,
  String body = 'Hello',
}) => <String, dynamic>{
  'id': id,
  'classId': 'c1',
  'parentId': parentId,
  'kind': kind,
  'body': body,
  'createdAt': '2026-01-07T10:00:00.000Z',
  'deletedAt': deletedAt,
  'author': <String, dynamic>{
    'id': 'u2',
    'name': 'Alex Chen',
    'pictureUrl': null,
    'roleInClass': 'student',
  },
  'upvotes': 3,
  'downvotes': 1,
  'score': 2,
  'myVote': 1,
  'replies': ?replies,
};

void main() {
  group('User', () {
    test('parses a teacher with a picture', () {
      final User parsed = User.fromJson(<String, dynamic>{
        'id': 'u1',
        'email': 'teacher@example.com',
        'name': 'Ms. Rivera',
        'pictureUrl': 'https://example.com/p.png',
        'role': 'teacher',
      });
      expect(parsed.id, 'u1');
      expect(parsed.email, 'teacher@example.com');
      expect(parsed.pictureUrl, 'https://example.com/p.png');
      expect(parsed.isTeacher, isTrue);
    });

    test('tolerates a null pictureUrl', () {
      final User parsed = User.fromJson(<String, dynamic>{
        'id': 'u2',
        'email': 'alex@example.com',
        'name': 'Alex Chen',
        'pictureUrl': null,
        'role': 'student',
      });
      expect(parsed.pictureUrl, isNull);
      expect(parsed.isTeacher, isFalse);
    });
  });

  group('ClassModel', () {
    test('parses a teacher class including joinCode', () {
      final ClassModel parsed = ClassModel.fromJson(<String, dynamic>{
        'id': 'c1',
        'name': 'Algebra II',
        'section': 'Period 3',
        'description': null,
        'color': '#B31412',
        'ownerId': 'u1',
        'ownerName': 'Ms. Rivera',
        'chatMode': 'react_only',
        'memberCount': 24,
        'myRole': 'teacher',
        'joinCode': 'ABCD1234',
        'createdAt': '2026-01-05T12:00:00.000Z',
      });
      expect(parsed.joinCode, 'ABCD1234');
      expect(parsed.isTeacher, isTrue);
      expect(parsed.isReactOnly, isTrue);
      expect(parsed.memberCount, 24);
      expect(parsed.createdAt, DateTime.utc(2026, 1, 5, 12));
      expect(parsed.initials, 'AI');
    });

    test('a student class has no joinCode key at all', () {
      final ClassModel parsed = ClassModel.fromJson(<String, dynamic>{
        'id': 'c2',
        'name': 'Biology',
        'section': null,
        'description': 'Cells',
        'color': '#188038',
        'ownerId': 'u1',
        'ownerName': 'Ms. Rivera',
        'chatMode': 'open',
        'memberCount': 12,
        'myRole': 'student',
        'createdAt': '2026-01-05T12:00:00.000Z',
      });
      expect(parsed.joinCode, isNull);
      // section is non-nullable on ClassModel, so a null in the payload
      // becomes an empty string.
      expect(parsed.section, '');
      expect(parsed.isTeacher, isFalse);
      expect(parsed.initials, 'BI');
    });

    test('applyUpdate keeps myRole and joinCode when the payload omits them', () {
      final ClassModel mine = ClassModel.fromJson(<String, dynamic>{
        'id': 'c1',
        'name': 'Algebra II',
        'section': 'Period 3',
        'description': null,
        'color': '#1A73E8',
        'ownerId': 'u1',
        'ownerName': 'Ms. Rivera',
        'chatMode': 'open',
        'memberCount': 24,
        'myRole': 'teacher',
        'joinCode': 'ABCD1234',
        'createdAt': '2026-01-05T12:00:00.000Z',
      });
      // Exactly what the class.updated frame carries.
      final ClassModel pushed = ClassModel.fromJson(<String, dynamic>{
        'id': 'c1',
        'name': 'Algebra II',
        'section': 'Period 3',
        'description': null,
        'color': '#1A73E8',
        'ownerId': 'u1',
        'ownerName': 'Ms. Rivera',
        'chatMode': 'react_only',
        'memberCount': 25,
        'createdAt': '2026-01-05T12:00:00.000Z',
      });
      expect(pushed.myRole, isNull);

      final ClassModel merged = mine.applyUpdate(pushed);
      expect(merged.chatMode, 'react_only');
      expect(merged.memberCount, 25);
      expect(merged.myRole, 'teacher');
      expect(merged.joinCode, 'ABCD1234');
    });
  });

  group('Member', () {
    test('parses with an email (teacher requester)', () {
      final Member parsed = Member.fromJson(<String, dynamic>{
        'id': 'u2',
        'name': 'Alex Chen',
        'pictureUrl': null,
        'roleInClass': 'student',
        'joinedAt': '2026-01-06T09:00:00.000Z',
        'email': 'alex@example.com',
      });
      expect(parsed.email, 'alex@example.com');
      expect(parsed.isTeacher, isFalse);
      expect(parsed.joinedAt, DateTime.utc(2026, 1, 6, 9));
    });

    test('parses without an email (student requester / member.joined)', () {
      final Member parsed = Member.fromJson(<String, dynamic>{
        'id': 'u1',
        'name': 'Ms. Rivera',
        'pictureUrl': null,
        'roleInClass': 'teacher',
        'joinedAt': '2026-01-06T09:00:00.000Z',
      });
      expect(parsed.email, isNull);
      expect(parsed.isTeacher, isTrue);
    });
  });

  group('Message', () {
    test('parses a top-level message with nested replies, oldest first', () {
      final Message parsed = Message.fromJson(
        _messageJson(
          replies: <Map<String, dynamic>>[
            _messageJson(id: 'r1', parentId: 'm1', body: 'First reply'),
            _messageJson(id: 'r2', parentId: 'm1', body: 'Second reply'),
          ],
        ),
      );
      expect(parsed.replies, hasLength(2));
      expect(parsed.replies.first.id, 'r1');
      expect(parsed.replies.first.parentId, 'm1');
      // Replies carry no `replies` key of their own.
      expect(parsed.replies.first.replies, isEmpty);
      expect(parsed.score, 2);
      expect(parsed.myVote, 1);
      expect(parsed.isAnnouncement, isFalse);
      expect(parsed.isDeleted, isFalse);
    });

    test('a missing replies key parses to an empty list', () {
      final Message parsed = Message.fromJson(_messageJson(id: 'r9'));
      expect(parsed.replies, isEmpty);
    });

    test('a deleted message has an empty body and deletedAt', () {
      final Message parsed = Message.fromJson(
        _messageJson(body: '', deletedAt: '2026-01-07T11:00:00.000Z'),
      );
      expect(parsed.body, '');
      expect(parsed.isDeleted, isTrue);
      expect(parsed.deletedAt, DateTime.utc(2026, 1, 7, 11));
    });

    test('announcement kind survives the round trip', () {
      final Message parsed = Message.fromJson(
        _messageJson(kind: 'announcement'),
      );
      expect(parsed.isAnnouncement, isTrue);
    });

    test('copyWith replaces votes and keeps replies', () {
      final Message parsed = Message.fromJson(
        _messageJson(
          replies: <Map<String, dynamic>>[_messageJson(id: 'r1')],
        ),
      );
      final Message updated = parsed.copyWith(
        upvotes: 9,
        downvotes: 0,
        score: 9,
        myVote: 0,
      );
      expect(updated.score, 9);
      expect(updated.myVote, 0);
      expect(updated.replies, hasLength(1));
      expect(updated.id, parsed.id);
    });
  });

  group('ChatEvent', () {
    test('ready', () {
      final ChatEvent? event = ChatEvent.tryParse(<String, dynamic>{
        'type': 'ready',
        'userId': 'u1',
      });
      expect(event, isA<ReadyEvent>());
      expect((event! as ReadyEvent).userId, 'u1');
    });

    test('subscribed', () {
      final ChatEvent? event = ChatEvent.tryParse(<String, dynamic>{
        'type': 'subscribed',
        'classId': 'c1',
      });
      expect((event! as SubscribedEvent).classId, 'c1');
    });

    test('error', () {
      final ChatEvent? event = ChatEvent.tryParse(<String, dynamic>{
        'type': 'error',
        'code': 'UNAUTHORIZED',
        'message': 'bad token',
      });
      final ChatErrorEvent parsed = event! as ChatErrorEvent;
      expect(parsed.code, 'UNAUTHORIZED');
      expect(parsed.message, 'bad token');
    });

    test('message.created carries a full Message', () {
      final ChatEvent? event = ChatEvent.tryParse(<String, dynamic>{
        'type': 'message.created',
        'classId': 'c1',
        'message': _messageJson(id: 'm7', replies: <Map<String, dynamic>>[]),
      });
      final MessageCreatedEvent parsed = event! as MessageCreatedEvent;
      expect(parsed.classId, 'c1');
      expect(parsed.message.id, 'm7');
    });

    test('message.deleted', () {
      final ChatEvent? event = ChatEvent.tryParse(<String, dynamic>{
        'type': 'message.deleted',
        'classId': 'c1',
        'messageId': 'm1',
      });
      final MessageDeletedEvent parsed = event! as MessageDeletedEvent;
      expect(parsed.messageId, 'm1');
    });

    test('vote.updated', () {
      final ChatEvent? event = ChatEvent.tryParse(<String, dynamic>{
        'type': 'vote.updated',
        'classId': 'c1',
        'messageId': 'm1',
        'upvotes': 4,
        'downvotes': 1,
        'score': 3,
      });
      final VoteUpdatedEvent parsed = event! as VoteUpdatedEvent;
      expect(parsed.upvotes, 4);
      expect(parsed.downvotes, 1);
      expect(parsed.score, 3);
    });

    test('class.updated carries a Class with no joinCode/myRole', () {
      final ChatEvent? event = ChatEvent.tryParse(<String, dynamic>{
        'type': 'class.updated',
        'classId': 'c1',
        'class': <String, dynamic>{
          'id': 'c1',
          'name': 'Algebra II',
          'section': 'Period 3',
          'description': null,
          'color': '#1A73E8',
          'ownerId': 'u1',
          'ownerName': 'Ms. Rivera',
          'chatMode': 'react_only',
          'memberCount': 25,
          'createdAt': '2026-01-05T12:00:00.000Z',
        },
      });
      final ClassUpdatedEvent parsed = event! as ClassUpdatedEvent;
      expect(parsed.classRoom.chatMode, 'react_only');
      expect(parsed.classRoom.myRole, isNull);
      expect(parsed.classRoom.joinCode, isNull);
    });

    test('member.joined carries a Member with no email', () {
      final ChatEvent? event = ChatEvent.tryParse(<String, dynamic>{
        'type': 'member.joined',
        'classId': 'c1',
        'member': <String, dynamic>{
          'id': 'u3',
          'name': 'Sam Patel',
          'pictureUrl': null,
          'roleInClass': 'student',
          'joinedAt': '2026-01-08T09:00:00.000Z',
        },
      });
      final MemberJoinedEvent parsed = event! as MemberJoinedEvent;
      expect(parsed.member.name, 'Sam Patel');
      expect(parsed.member.email, isNull);
    });

    test('unmodelled frames (pong) parse to null', () {
      expect(ChatEvent.tryParse(<String, dynamic>{'type': 'pong'}), isNull);
      expect(ChatEvent.tryParse(<String, dynamic>{}), isNull);
    });
  });
}
