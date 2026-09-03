import 'package:clubyou/class_model.dart';
import 'package:clubyou/home_screen.dart';
import 'package:clubyou/screens/join_class_screen.dart';
import 'package:clubyou/services/class_chat_api.dart';
import 'package:clubyou/services/fakes.dart';
import 'package:clubyou/services/locator.dart';
import 'package:clubyou/services/session.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_data.dart';

void main() {
  tearDown(() async => Services.clearSession());

  Future<FakeClassChatApi> pumpClasses(
    WidgetTester tester, {
    required bool asTeacher,
    required List<ClassModel> classes,
  }) async {
    final FakeClassChatApi api = FakeClassChatApi(
      classes: classes,
      currentUser: user(
        id: asTeacher ? 'u1' : 'u2',
        name: asTeacher ? 'Ms. Rivera' : 'Alex Chen',
        email: asTeacher ? 'teacher@example.com' : 'alex@example.com',
        role: asTeacher ? 'teacher' : 'student',
      ),
    );
    Services.api = api;
    Services.auth = FakeAuthService();
    Services.session = Session(token: 'tok', user: api.currentUser!);
    await tester.pumpWidget(MaterialApp(home: const HomeScreen()));
    await tester.pumpAndSettle();
    return api;
  }

  testWidgets('a tile shows the name, section, member count and initials', (
    WidgetTester tester,
  ) async {
    await pumpClasses(
      tester,
      asTeacher: true,
      classes: <ClassModel>[classRoom()],
    );

    expect(find.byKey(const Key('home-list')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('class-tile-c1')), findsOneWidget);
    expect(find.text('Algebra II'), findsOneWidget);
    expect(find.text('Period 3 · 24 members'), findsOneWidget);
    // The avatar shows the class initials.
    expect(find.text('AI'), findsOneWidget);
  });

  testWidgets('a class with one member reads "1 member", not "1 members"', (
    WidgetTester tester,
  ) async {
    await pumpClasses(
      tester,
      asTeacher: true,
      classes: <ClassModel>[classRoom(memberCount: 1)],
    );

    expect(find.text('Period 3 · 1 member'), findsOneWidget);
  });

  testWidgets('a react_only class is flagged with the Reactions only chip', (
    WidgetTester tester,
  ) async {
    await pumpClasses(
      tester,
      asTeacher: false,
      classes: <ClassModel>[
        classRoom(myRole: 'student', joinCode: null, chatMode: 'react_only'),
      ],
    );

    expect(find.text('Reactions only'), findsOneWidget);
  });

  testWidgets('an open class shows no Reactions only chip', (
    WidgetTester tester,
  ) async {
    await pumpClasses(
      tester,
      asTeacher: false,
      classes: <ClassModel>[classRoom(myRole: 'student', joinCode: null)],
    );

    expect(find.text('Reactions only'), findsNothing);
  });

  testWidgets('a teacher gets the QR shortcut and the create/join menu', (
    WidgetTester tester,
  ) async {
    await pumpClasses(
      tester,
      asTeacher: true,
      classes: <ClassModel>[classRoom()],
    );

    expect(find.byKey(const ValueKey<String>('class-qr-c1')), findsOneWidget);

    await tester.tap(find.byKey(const Key('home-fab')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('menu-create-class')), findsOneWidget);
    expect(find.byKey(const Key('menu-join-class')), findsOneWidget);
  });

  testWidgets('the app bar + opens the same menu as the FAB', (
    WidgetTester tester,
  ) async {
    await pumpClasses(
      tester,
      asTeacher: true,
      classes: <ClassModel>[classRoom()],
    );

    await tester.tap(find.byKey(const Key('home-add')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('menu-create-class')), findsOneWidget);
  });

  testWidgets('a student gets no QR shortcut and goes straight to Join', (
    WidgetTester tester,
  ) async {
    await pumpClasses(
      tester,
      asTeacher: false,
      classes: <ClassModel>[classRoom(myRole: 'student', joinCode: null)],
    );

    expect(find.byKey(const ValueKey<String>('class-qr-c1')), findsNothing);

    await tester.tap(find.byKey(const Key('home-fab')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('menu-create-class')), findsNothing);
    expect(find.byType(JoinClassScreen), findsOneWidget);
  });

  testWidgets('with no classes the empty state explains what to do', (
    WidgetTester tester,
  ) async {
    await pumpClasses(tester, asTeacher: false, classes: <ClassModel>[]);

    expect(find.byKey(const Key('home-list')), findsNothing);
    expect(find.byKey(const Key('home-empty')), findsOneWidget);
    expect(
      find.text('No classes yet — join one with a code or QR'),
      findsOneWidget,
    );
  });

  testWidgets('a failed load shows the message and a working Retry', (
    WidgetTester tester,
  ) async {
    final FakeClassChatApi api = FakeClassChatApi(
      classes: <ClassModel>[classRoom()],
      currentUser: user(),
    );
    // Cleared by the failed call, so Retry gets the list.
    api.listClassesFailure = ApiException('INTERNAL', 500, 'Server fell over.');
    Services.api = api;
    Services.auth = FakeAuthService();
    Services.session = Session(token: 'tok', user: api.currentUser!);

    await tester.pumpWidget(MaterialApp(home: const HomeScreen()));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('home-error')), findsOneWidget);
    expect(find.text('Server fell over.'), findsOneWidget);

    await tester.tap(find.byKey(const Key('home-retry')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('home-list')), findsOneWidget);
    expect(find.text('Algebra II'), findsOneWidget);
  });

  testWidgets('the account menu shows who I am and can sign out', (
    WidgetTester tester,
  ) async {
    final FakeClassChatApi api = await pumpClasses(
      tester,
      asTeacher: true,
      classes: <ClassModel>[classRoom()],
    );

    await tester.tap(find.byKey(const Key('account-menu')));
    await tester.pumpAndSettle();
    expect(find.text('Ms. Rivera'), findsWidgets);
    expect(find.text('teacher@example.com'), findsOneWidget);

    await tester.tap(find.byKey(const Key('menu-sign-out')));
    await tester.pumpAndSettle();

    expect(api.loggedOut, isTrue);
    expect((Services.auth as FakeAuthService).signedOut, isTrue);
    expect(Services.session, isNull);
  });
}
