import 'package:clubyou/models/chat_event.dart';
import 'package:clubyou/class_model.dart';
import 'package:clubyou/models/member.dart';
import 'package:clubyou/models/message.dart';
import 'package:clubyou/chat_screen.dart';
import 'package:clubyou/services/fakes.dart';
import 'package:clubyou/services/locator.dart';
import 'package:clubyou/services/session.dart';
import 'package:clubyou/widgets/message_tile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_data.dart';

void main() {

  late FakeClassChatApi api;
  late FakeChatSocket socket;

  tearDown(() async => Services.clearSession());

  /// Wires the fakes and pumps ChatScreen for [room].
  Future<void> pumpChat(
    WidgetTester tester, {
    required ClassModel room,
    required bool asTeacher,
    List<Message> messages = const <Message>[],
    List<Member> members = const <Member>[],
  }) async {
    api = FakeClassChatApi(
      classes: <ClassModel>[room],
      currentUser: user(
        id: asTeacher ? 'u1' : 'u2',
        name: asTeacher ? 'Ms. Rivera' : 'Alex Chen',
        email: asTeacher ? 'teacher@example.com' : 'alex@example.com',
        role: asTeacher ? 'teacher' : 'student',
      ),
      messagesByClass: <String, List<Message>>{
        room.id: List<Message>.of(messages),
      },
      membersByClass: <String, List<Member>>{room.id: List<Member>.of(members)},
    );
    socket = FakeChatSocket();
    Services.api = api;
    Services.auth = FakeAuthService();
    Services.socketFactory = () => socket;
    Services.session = Session(token: 'tok', user: api.currentUser!);

    await tester.pumpWidget(
      MaterialApp(
        home: ChatScreen(classModel: room),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('messages render newest-first with their author and score', (
    WidgetTester tester,
  ) async {
    await pumpChat(
      tester,
      room: classRoom(myRole: 'student', joinCode: null),
      asTeacher: false,
      messages: <Message>[
        message(id: 'm2', body: 'Newer message', upvotes: 3, downvotes: 1),
        message(id: 'm1', body: 'Older message'),
      ],
    );

    expect(find.byType(MessageTile), findsNWidgets(2));
    expect(find.text('Newer message'), findsOneWidget);
    expect(find.text('Older message'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('score-m2')), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const ValueKey<String>('score-m2'))).data,
      '2',
    );
    expect(socket.connectedWith, 'tok');
    expect(socket.subscribed, contains('c1'));
  });

  testWidgets('an announcement is labelled and gets its own styling', (
    WidgetTester tester,
  ) async {
    await pumpChat(
      tester,
      room: classRoom(myRole: 'student', joinCode: null),
      asTeacher: false,
      messages: <Message>[
        message(
          id: 'm3',
          kind: 'announcement',
          body: 'Quiz moved to Friday',
          authorName: 'Ms. Rivera',
          authorRole: 'teacher',
        ),
      ],
    );

    expect(find.text('Announcement'), findsOneWidget);
    expect(find.text('Quiz moved to Friday'), findsOneWidget);
    expect(find.text('Teacher'), findsOneWidget);
  });

  testWidgets('a deleted message reads "Message deleted"', (
    WidgetTester tester,
  ) async {
    await pumpChat(
      tester,
      room: classRoom(myRole: 'student', joinCode: null),
      asTeacher: false,
      messages: <Message>[
        message(id: 'm4', body: '', deletedAt: DateTime.utc(2026, 1, 7, 11)),
      ],
    );

    expect(find.text('Message deleted'), findsOneWidget);
  });

  testWidgets('replies render indented under their parent, oldest first', (
    WidgetTester tester,
  ) async {
    await pumpChat(
      tester,
      room: classRoom(myRole: 'student', joinCode: null),
      asTeacher: false,
      messages: <Message>[
        message(
          id: 'm1',
          body: 'Parent',
          replies: <Message>[
            message(id: 'r1', parentId: 'm1', body: 'First reply'),
            message(id: 'r2', parentId: 'm1', body: 'Second reply'),
          ],
        ),
      ],
    );

    expect(find.text('Parent'), findsOneWidget);
    expect(find.text('First reply'), findsOneWidget);
    expect(find.text('Second reply'), findsOneWidget);

    // Parent above first reply above second reply, and the replies indented.
    final double parentY = tester.getTopLeft(find.text('Parent')).dy;
    final double firstY = tester.getTopLeft(find.text('First reply')).dy;
    final double secondY = tester.getTopLeft(find.text('Second reply')).dy;
    expect(parentY, lessThan(firstY));
    expect(firstY, lessThan(secondY));
    expect(
      tester.getTopLeft(find.text('First reply')).dx,
      greaterThan(tester.getTopLeft(find.text('Parent')).dx),
    );

    // The contract forbids reply-to-reply, so replies carry no Reply action.
    expect(find.byKey(const ValueKey<String>('reply-m1')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('reply-r1')), findsNothing);
  });

  testWidgets('the reply flow posts with parentId and shows the new reply', (
    WidgetTester tester,
  ) async {
    await pumpChat(
      tester,
      room: classRoom(myRole: 'student', joinCode: null),
      asTeacher: false,
      messages: <Message>[message(id: 'm1', body: 'Parent')],
    );

    await tester.tap(find.byKey(const ValueKey<String>('reply-m1')));
    await tester.pumpAndSettle();
    expect(find.text('Replying to Alex Chen'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('composer-field')),
      'Here is my answer',
    );
    await tester.tap(find.byKey(const Key('composer-send')));
    await tester.pumpAndSettle();

    expect(api.lastPostedMessage?['parentId'], 'm1');
    expect(api.lastPostedMessage?['body'], 'Here is my answer');
    expect(api.lastPostedMessage?['kind'], 'message');
    expect(find.text('Here is my answer'), findsOneWidget);
    // Reply mode is cleared after sending.
    expect(find.text('Replying to Alex Chen'), findsNothing);
  });

  testWidgets('an upvote updates the score', (WidgetTester tester) async {
    await pumpChat(
      tester,
      room: classRoom(myRole: 'student', joinCode: null),
      asTeacher: false,
      messages: <Message>[message(id: 'm1', body: 'Parent', upvotes: 2)],
    );

    expect(
      tester.widget<Text>(find.byKey(const ValueKey<String>('score-m1'))).data,
      '2',
    );

    await tester.tap(find.byKey(const ValueKey<String>('upvote-m1')));
    await tester.pumpAndSettle();

    expect(
      tester.widget<Text>(find.byKey(const ValueKey<String>('score-m1'))).data,
      '3',
    );
    expect(api.calls, contains('PUT /messages/m1/vote'));

    // Tapping the active arrow again removes the vote.
    await tester.tap(find.byKey(const ValueKey<String>('upvote-m1')));
    await tester.pumpAndSettle();
    expect(
      tester.widget<Text>(find.byKey(const ValueKey<String>('score-m1'))).data,
      '2',
    );
  });

  testWidgets('a student in react_only sees the banner and a dead composer', (
    WidgetTester tester,
  ) async {
    await pumpChat(
      tester,
      room: classRoom(
        myRole: 'student',
        joinCode: null,
        chatMode: 'react_only',
      ),
      asTeacher: false,
      messages: <Message>[message(id: 'm1', body: 'Parent')],
    );

    expect(find.byKey(const Key('react-only-banner')), findsOneWidget);
    expect(find.byKey(const Key('composer-disabled-hint')), findsOneWidget);
    final TextField field = tester.widget<TextField>(
      find.byKey(const Key('composer-field')),
    );
    expect(field.enabled, isFalse);
    final IconButton send = tester.widget<IconButton>(
      find.byKey(const Key('composer-send')),
    );
    expect(send.onPressed, isNull);
    // Voting is still open.
    expect(find.byKey(const ValueKey<String>('upvote-m1')), findsOneWidget);
  });

  testWidgets('a teacher in react_only can still post and announce', (
    WidgetTester tester,
  ) async {
    await pumpChat(
      tester,
      room: classRoom(chatMode: 'react_only'),
      asTeacher: true,
      messages: <Message>[],
    );

    expect(find.byKey(const Key('react-only-banner')), findsNothing);
    final TextField field = tester.widget<TextField>(
      find.byKey(const Key('composer-field')),
    );
    expect(field.enabled, isTrue);
    expect(find.byKey(const Key('composer-announce')), findsOneWidget);

    await tester.tap(find.byKey(const Key('composer-announce')));
    await tester.pump();
    await tester.enterText(
      find.byKey(const Key('composer-field')),
      'Quiz on Friday',
    );
    await tester.tap(find.byKey(const Key('composer-send')));
    await tester.pumpAndSettle();

    expect(api.lastPostedMessage?['kind'], 'announcement');
    expect(find.text('Announcement'), findsOneWidget);
    expect(find.text('Quiz on Friday'), findsOneWidget);
  });

  testWidgets('a student never sees the Announce toggle', (
    WidgetTester tester,
  ) async {
    await pumpChat(
      tester,
      room: classRoom(myRole: 'student', joinCode: null),
      asTeacher: false,
    );

    expect(find.byKey(const Key('composer-announce')), findsNothing);
  });

  testWidgets('the drawer lists Teachers then Students, with the badge', (
    WidgetTester tester,
  ) async {
    await pumpChat(
      tester,
      room: classRoom(),
      asTeacher: true,
      members: <Member>[
        member(
          id: 'u1',
          name: 'Ms. Rivera',
          roleInClass: 'teacher',
          email: 'teacher@example.com',
        ),
        member(id: 'u2', name: 'Alex Chen', email: 'alex@example.com'),
      ],
    );

    tester.state<ScaffoldState>(find.byType(Scaffold)).openDrawer();
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('members-drawer')), findsOneWidget);
    expect(find.text('Teachers'), findsOneWidget);
    expect(find.text('Students'), findsOneWidget);
    expect(find.text('Teacher'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('member-u1')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('member-u2')), findsOneWidget);
    // Teacher-only settings.
    expect(find.byKey(const Key('react-only-switch')), findsOneWidget);
    expect(find.byKey(const Key('drawer-show-qr')), findsOneWidget);
  });

  testWidgets('a student drawer has no class settings', (
    WidgetTester tester,
  ) async {
    await pumpChat(
      tester,
      room: classRoom(myRole: 'student', joinCode: null),
      asTeacher: false,
      members: <Member>[member(id: 'u2', name: 'Alex Chen')],
    );

    tester.state<ScaffoldState>(find.byType(Scaffold)).openDrawer();
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('react-only-switch')), findsNothing);
    expect(find.byKey(const Key('drawer-show-qr')), findsNothing);
  });

  testWidgets('the reactions-only switch PATCHes the class', (
    WidgetTester tester,
  ) async {
    await pumpChat(tester, room: classRoom(), asTeacher: true);

    tester.state<ScaffoldState>(find.byType(Scaffold)).openDrawer();
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('react-only-switch')));
    await tester.pumpAndSettle();

    expect(api.calls, contains('PATCH /classes/c1'));
    expect(find.text('Reactions only'), findsWidgets);
  });

  testWidgets('a message.created event from the socket appends the message', (
    WidgetTester tester,
  ) async {
    await pumpChat(
      tester,
      room: classRoom(myRole: 'student', joinCode: null),
      asTeacher: false,
      messages: <Message>[message(id: 'm1', body: 'Parent')],
    );

    socket.emit(
      MessageCreatedEvent(
        classId: 'c1',
        message: message(
          id: 'm99',
          body: 'Pushed over the socket',
          authorName: 'Ms. Rivera',
          authorRole: 'teacher',
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Pushed over the socket'), findsOneWidget);
    expect(find.byType(MessageTile), findsNWidgets(2));

    // The same id arriving twice must not duplicate the tile.
    socket.emit(
      MessageCreatedEvent(
        classId: 'c1',
        message: message(id: 'm99', body: 'Pushed over the socket'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(MessageTile), findsNWidgets(2));
  });

  testWidgets('a class.updated event flips the reactions-only banner on', (
    WidgetTester tester,
  ) async {
    await pumpChat(
      tester,
      room: classRoom(myRole: 'student', joinCode: null),
      asTeacher: false,
      messages: <Message>[message(id: 'm1', body: 'Parent')],
    );

    expect(find.byKey(const Key('react-only-banner')), findsNothing);
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('composer-field')))
          .enabled,
      isTrue,
    );

    socket.emit(
      ClassUpdatedEvent(
        classId: 'c1',
        // The frame carries no myRole / joinCode.
        classRoom: classRoom(
          chatMode: 'react_only',
          myRole: null,
          joinCode: null,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('react-only-banner')), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('composer-field')))
          .enabled,
      isFalse,
    );
  });

  testWidgets('a message.deleted event blanks the message in place', (
    WidgetTester tester,
  ) async {
    await pumpChat(
      tester,
      room: classRoom(myRole: 'student', joinCode: null),
      asTeacher: false,
      messages: <Message>[message(id: 'm1', body: 'Parent')],
    );

    socket.emit(
      const MessageDeletedEvent(classId: 'c1', messageId: 'm1'),
    );
    await tester.pumpAndSettle();

    expect(find.text('Parent'), findsNothing);
    expect(find.text('Message deleted'), findsOneWidget);
  });

  testWidgets('a vote.updated event keeps my own vote', (
    WidgetTester tester,
  ) async {
    await pumpChat(
      tester,
      room: classRoom(myRole: 'student', joinCode: null),
      asTeacher: false,
      messages: <Message>[
        message(id: 'm1', body: 'Parent', upvotes: 2, myVote: 1),
      ],
    );

    socket.emit(
      const VoteUpdatedEvent(
        classId: 'c1',
        messageId: 'm1',
        upvotes: 5,
        downvotes: 1,
        score: 4,
      ),
    );
    await tester.pumpAndSettle();

    expect(
      tester.widget<Text>(find.byKey(const ValueKey<String>('score-m1'))).data,
      '4',
    );
    final MessageTile tile = tester.widget<MessageTile>(
      find.byType(MessageTile),
    );
    expect(tile.message.myVote, 1);
  });

  testWidgets('the chat unsubscribes when the screen goes away', (
    WidgetTester tester,
  ) async {
    await pumpChat(
      tester,
      room: classRoom(myRole: 'student', joinCode: null),
      asTeacher: false,
    );

    await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
    await tester.pumpAndSettle();

    expect(socket.unsubscribed, contains('c1'));
  });
}
