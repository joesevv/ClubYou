// End-to-end pass over the real stack: this app talking to a running ClassChat
// server (http://10.0.2.2:8080 by default) over REST and the live WebSocket.
// Nothing is faked — Services.api / Services.socket stay the production
// implementations.
//
// The flow runs two accounts in sequence on one device:
//   A. the teacher creates a class, posts a message and an announcement,
//   B. the student joins by code, replies and votes, while the *teacher* acts
//      over plain HTTP from inside the test so the student's screen has to be
//      updated by WebSocket broadcasts alone,
//   C. the teacher signs back in and sees everything persisted.
//
// Run with:
//   flutter drive --driver=test_driver/integration_test.dart \
//     --target=integration_test/app_flow_test.dart -d emulator-5554
import 'dart:io';

import 'package:clubyou/config/app_config.dart';
import 'package:clubyou/main.dart' as app;
import 'package:clubyou/class_model.dart';
import 'package:clubyou/services/class_chat_api.dart';
import 'package:clubyou/services/http_class_chat_api.dart';
import 'package:clubyou/widgets/message_tile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:integration_test/integration_test.dart';

const Duration _short = Duration(seconds: 15);
const Duration _long = Duration(seconds: 45);

/// Pumps in 100 ms steps until [ready] is true. WebSocket-delivered UI changes
/// never quiesce the way a local setState does, so pumpAndSettle is useless for
/// them — this is the only wait primitive the flow uses.
Future<bool> waitUntil(
  WidgetTester tester,
  bool Function() ready, {
  Duration timeout = _short,
}) async {
  final DateTime deadline = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(deadline)) {
    if (ready()) {
      return true;
    }
    await tester.pump(const Duration(milliseconds: 100));
  }
  return ready();
}

/// [waitUntil] that fails the test instead of returning false.
Future<void> pumpUntilTrue(
  WidgetTester tester,
  bool Function() ready, {
  required String describe,
  Duration timeout = _short,
}) async {
  if (await waitUntil(tester, ready, timeout: timeout)) {
    return;
  }
  fail('Timed out after ${timeout.inSeconds}s waiting for: $describe');
}

Future<void> pumpUntil(
  WidgetTester tester,
  Finder finder, {
  Duration timeout = _short,
}) => pumpUntilTrue(
  tester,
  () => finder.evaluate().isNotEmpty,
  describe: finder.describeMatch(Plurality.one),
  timeout: timeout,
);

void main() {
  final IntegrationTestWidgetsFlutterBinding binding =
      IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  bool surfaceConverted = false;

  /// Android needs the Flutter surface converted to an image view once before
  /// any screenshot; the binding reverts it in its own tearDown.
  Future<void> screenshot(WidgetTester tester, String name) async {
    if (Platform.isAndroid && !surfaceConverted) {
      await binding.convertFlutterSurfaceToImage();
      surfaceConverted = true;
    }
    // Drop focus first: a visible soft keyboard shrinks the Flutter viewport
    // and leaves a dead band across the bottom of the capture.
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    await binding.takeScreenshot(name);
    debugPrint('[flow] screenshot $name');
  }

  /// The id of the one message tile whose body is [body].
  String messageIdFor(WidgetTester tester, String body) {
    final Finder tile = find.ancestor(
      of: find.text(body),
      matching: find.byType(MessageTile),
    );
    expect(tile, findsOneWidget, reason: 'one message tile reading "$body"');
    return tester.widget<MessageTile>(tile).message.id;
  }

  /// The rendered score of [messageId], or null while the tile is absent.
  String? scoreOf(WidgetTester tester, String messageId) {
    final Finder finder = find.byKey(ValueKey<String>('score-$messageId'));
    if (finder.evaluate().isEmpty) {
      return null;
    }
    return tester.widget<Text>(finder).data;
  }

  /// Taps [finder] once it exists AND the transition that brought it in has
  /// finished. A tap landing mid-transition is swallowed by the route's
  /// AbsorbPointer and does nothing at all, which shows up much later as a
  /// mystery timeout.
  Future<void> tapWhenReady(
    WidgetTester tester,
    Finder finder, {
    Duration timeout = _short,
  }) async {
    await pumpUntil(tester, finder, timeout: timeout);
    await tester.pump(const Duration(milliseconds: 700));
    await tester.tap(finder);
    await tester.pump(const Duration(milliseconds: 200));
  }

  Future<void> signInWithPreset(WidgetTester tester, String preset) async {
    await pumpUntil(
      tester,
      find.byKey(const Key('signin-dev-card')),
      timeout: _long,
    );
    await tester.tap(find.byKey(Key('signin-preset-$preset')));
    await pumpUntil(tester, find.text('My Classes'), timeout: _long);
    // GET /classes runs from initState; if that one request fails the grid is
    // replaced by an error + Retry. Say so loudly, then recover like a user.
    final Finder loadError = find.textContaining("Can't reach the ClubYou");
    if (await waitUntil(
      tester,
      () => loadError.evaluate().isNotEmpty,
      timeout: const Duration(seconds: 5),
    )) {
      debugPrint('[flow] WARNING: GET /classes failed on first paint; retrying');
      await tester.tap(find.text('Retry'));
      await pumpUntilTrue(
        tester,
        () => loadError.evaluate().isEmpty,
        describe: 'the classes grid to load after Retry',
        timeout: _long,
      );
    }
    debugPrint('[flow] signed in as $preset');
  }

  Future<void> signOut(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('account-menu')));
    await tapWhenReady(tester, find.byKey(const Key('menu-sign-out')));
    await pumpUntil(
      tester,
      find.byKey(const Key('signin-dev-card')),
      timeout: _long,
    );
    debugPrint('[flow] signed out');
  }

  Future<void> sendFromComposer(WidgetTester tester, String body) async {
    await tester.enterText(find.byKey(const Key('composer-field')), body);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(find.byKey(const Key('composer-send')));
    await pumpUntil(tester, find.text(body));
  }

  /// The chat screen's Scaffold owns a drawer, so its AppBar shows the
  /// hamburger and never a back arrow — the way out is the Android system back
  /// button, which lands on Navigator.pop.
  Future<void> systemBack(WidgetTester tester) async {
    tester.firstState<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> openMembersDrawer(WidgetTester tester) async {
    final Finder button = find.byTooltip('Open navigation menu');
    if (button.evaluate().isNotEmpty) {
      await tester.tap(button);
    } else {
      tester.firstState<ScaffoldState>(find.byType(Scaffold)).openDrawer();
    }
    await pumpUntil(tester, find.byKey(const Key('members-drawer')));
    await tester.pump(const Duration(milliseconds: 500)); // finish the slide
  }

  Future<void> closeMembersDrawer(WidgetTester tester) async {
    tester.firstState<ScaffoldState>(find.byType(Scaffold)).closeDrawer();
    await pumpUntilTrue(
      tester,
      () => find.byKey(const Key('members-drawer')).evaluate().isEmpty,
      describe: 'the members drawer to close',
    );
  }

  /// Vertical position of a widget inside the open drawer — used to prove the
  /// Teachers/Students grouping rather than just "the name is somewhere".
  double drawerTextY(WidgetTester tester, String text) => tester
      .getTopLeft(
        find.descendant(
          of: find.byKey(const Key('members-drawer')),
          matching: find.text(text),
        ),
      )
      .dy;

  testWidgets('teacher and student over the real server and WebSocket', (
    WidgetTester tester,
  ) async {
    // The server DB persists between runs, so every run needs its own class.
    final String className =
        'Intro to CS ${DateTime.now().millisecondsSinceEpoch % 1000000}';
    debugPrint('[flow] base url $kApiBaseUrl, class "$className"');

    app.main();

    // ------------------------------------------------------------ Phase A
    await pumpUntil(
      tester,
      find.byKey(const Key('signin-dev-card')),
      timeout: _long,
    );
    expect(
      find.byKey(const Key('signin-preset-teacher')),
      findsOneWidget,
      reason: 'the server reported devLogin: true',
    );
    await signInWithPreset(tester, 'teacher');
    await screenshot(tester, '01_teacher_classes');

    await tester.tap(find.byKey(const Key('home-fab')));
    await tapWhenReady(tester, find.byKey(const Key('menu-create-class')));
    await pumpUntil(tester, find.byKey(const Key('create-name')));

    await tester.enterText(find.byKey(const Key('create-name')), className);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.enterText(
      find.byKey(const Key('create-section')),
      'Fall 2026',
    );
    await tester.pump(const Duration(milliseconds: 200));
    await tester.ensureVisible(find.byKey(const Key('create-color-#1E88E5')));
    await tester.tap(find.byKey(const Key('create-color-#1E88E5')));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.ensureVisible(find.byKey(const Key('create-submit')));
    await tester.tap(find.byKey(const Key('create-submit')));

    await pumpUntil(
      tester,
      find.byKey(const Key('qr-join-code')),
      timeout: _long,
    );
    final String joinCode = tester
        .widget<SelectableText>(find.byKey(const Key('qr-join-code')))
        .data!;
    expect(joinCode, matches(RegExp(r'^[A-Z2-9]{8}$')));
    debugPrint('[flow] join code $joinCode');
    await screenshot(tester, '02_teacher_qr');

    await tester.pump(const Duration(milliseconds: 700)); // let the push land
    await tester.pageBack(); // QR -> create screen, which pops itself.
    await pumpUntil(tester, find.text('My Classes'), timeout: _long);
    final Finder tileByName = find.ancestor(
      of: find.text(className),
      matching: find.byType(ListTile),
    );
    await pumpUntil(tester, tileByName, timeout: _long);
    final String classId =
        ((tester.widget<ListTile>(tileByName).key! as ValueKey<String>).value)
            .substring('class-tile-'.length);
    final Finder classCard = find.byKey(ValueKey<String>('class-tile-$classId'));
    expect(classCard, findsOneWidget);
    debugPrint('[flow] class id $classId');

    await tester.tap(classCard);
    await pumpUntil(
      tester,
      find.byKey(const Key('composer-field')),
      timeout: _long,
    );

    await sendFromComposer(tester, 'Welcome everyone');
    await tester.tap(find.byKey(const Key('composer-announce')));
    await tester.pump(const Duration(milliseconds: 300));
    await sendFromComposer(tester, 'Quiz on Friday');

    final String quizId = messageIdFor(tester, 'Quiz on Friday');
    expect(
      find.descendant(
        of: find.byKey(ValueKey<String>('message-$quizId')),
        matching: find.text('Announcement'),
      ),
      findsOneWidget,
      reason: 'the announcement label renders on the announcement',
    );
    await screenshot(tester, '03_teacher_chat');

    await systemBack(tester); // chat -> classes
    await pumpUntil(tester, find.text('My Classes'), timeout: _long);
    await signOut(tester);

    // ------------------------------------------------------------ Phase B
    await signInWithPreset(tester, 'student');
    expect(
      classCard,
      findsNothing,
      reason: 'the student has not joined the class yet',
    );

    await tester.tap(find.byKey(const Key('home-fab')));
    await pumpUntil(
      tester,
      find.byKey(const Key('join-code-field')),
      timeout: _long,
    );
    await tester.enterText(find.byKey(const Key('join-code-field')), joinCode);
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('join-code-field')))
          .controller
          ?.text,
      joinCode,
      reason: 'the code really is in the field before submitting',
    );
    await tester.tap(find.byKey(const Key('join-submit')));

    final Finder composer = find.byKey(const Key('composer-field'));
    final bool landedInChat = await waitUntil(
      tester,
      () => composer.evaluate().isNotEmpty,
      timeout: _long,
    );
    if (!landedInChat) {
      // Still on the join screen means the POST failed — say why, don't just
      // time out on a finder somewhere else.
      final Finder joinError = find.byKey(const Key('join-error'));
      if (joinError.evaluate().isNotEmpty) {
        fail('Join failed: "${tester.widget<Text>(joinError).data}"');
      }
      // Fallback: the app dropped back to the grid instead of opening the chat.
      await pumpUntil(tester, classCard, timeout: _long);
      await tester.tap(classCard);
      await pumpUntil(tester, composer, timeout: _long);
    }
    debugPrint('[flow] student in chat (auto-opened: $landedInChat)');

    await pumpUntil(tester, find.text('Welcome everyone'), timeout: _long);
    expect(find.text('Welcome everyone'), findsOneWidget);
    expect(find.text('Quiz on Friday'), findsOneWidget);
    expect(find.text('Announcement'), findsOneWidget);

    await sendFromComposer(tester, 'Hi, I am Alex');

    final String welcomeId = messageIdFor(tester, 'Welcome everyone');
    await tester.tap(find.byKey(ValueKey<String>('reply-$welcomeId')));
    await pumpUntil(tester, find.byKey(const Key('composer-cancel-reply')));
    await sendFromComposer(tester, 'Thanks!');
    final Finder replyTile = find.ancestor(
      of: find.text('Thanks!'),
      matching: find.byType(MessageTile),
    );
    expect(
      tester.widget<MessageTile>(replyTile).isReply,
      isTrue,
      reason: 'the reply renders indented under its parent',
    );
    expect(tester.widget<MessageTile>(replyTile).message.parentId, welcomeId);

    final String announcementId = messageIdFor(tester, 'Quiz on Friday');
    await tester.tap(find.byKey(ValueKey<String>('upvote-$announcementId')));
    await pumpUntilTrue(
      tester,
      () => scoreOf(tester, announcementId) == '1',
      describe: 'the announcement score to read 1 after the student upvote',
    );

    // --- the teacher now acts over plain HTTP, from inside this test ---------
    final HttpClassChatApi teacherApi = HttpClassChatApi(
      client: http.Client(),
      baseUrl: kApiBaseUrl,
    );
    final AuthResult teacherAuth = await teacherApi.authDev(
      email: 'teacher@example.com',
      name: 'Ms. Rivera',
      role: 'teacher',
    );
    teacherApi.token = teacherAuth.token;
    final List<ClassModel> teacherClasses = await teacherApi.listClasses();
    final ClassModel taught = teacherClasses.firstWhere(
      (ClassModel c) => c.name == className,
    );
    expect(taught.id, classId, reason: 'same class as the one on screen');

    // (1) message.created must reach the student with no refresh.
    await teacherApi.postMessage(taught.id, body: 'Live from the teacher');
    await pumpUntil(
      tester,
      find.text('Live from the teacher'),
      timeout: const Duration(seconds: 20),
    );

    // (2) vote.updated.
    final String alexId = messageIdFor(tester, 'Hi, I am Alex');
    await teacherApi.vote(alexId, 1);
    await pumpUntilTrue(
      tester,
      () => scoreOf(tester, alexId) == '1',
      describe: "vote.updated to raise the student's message to 1",
      timeout: const Duration(seconds: 20),
    );

    // (3) class.updated.
    await teacherApi.updateClass(taught.id, chatMode: 'react_only');
    await pumpUntil(
      tester,
      find.byKey(const Key('react-only-banner')),
      timeout: const Duration(seconds: 20),
    );
    expect(find.byKey(const Key('composer-disabled-hint')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('chat-mode-chip')),
        matching: find.text('Reactions only'),
      ),
      findsOneWidget,
    );
    await screenshot(tester, '04_student_react_only');

    // Voting still works while chat is locked.
    final String liveId = messageIdFor(tester, 'Live from the teacher');
    await tester.tap(find.byKey(ValueKey<String>('downvote-$liveId')));
    await pumpUntilTrue(
      tester,
      () => scoreOf(tester, liveId) == '-1',
      describe: 'the downvote to land while the class is reactions-only',
    );

    await openMembersDrawer(tester);
    await pumpUntil(
      tester,
      find.descendant(
        of: find.byKey(const Key('members-drawer')),
        matching: find.text('Alex Chen'),
      ),
    );
    final double teachersY = drawerTextY(tester, 'Teachers');
    final double riveraY = drawerTextY(tester, 'Ms. Rivera');
    final double studentsY = drawerTextY(tester, 'Students');
    final double alexY = drawerTextY(tester, 'Alex Chen');
    expect(
      teachersY < riveraY && riveraY < studentsY && studentsY < alexY,
      isTrue,
      reason:
          'Ms. Rivera under Teachers, Alex Chen under Students '
          '(y: $teachersY, $riveraY, $studentsY, $alexY)',
    );
    expect(
      find.byKey(const Key('react-only-switch')),
      findsNothing,
      reason: 'class settings are teacher-only',
    );
    await screenshot(tester, '05_student_drawer');

    await closeMembersDrawer(tester);
    await systemBack(tester); // chat -> classes
    await pumpUntil(tester, find.text('My Classes'), timeout: _long);
    await signOut(tester);

    // ------------------------------------------------------------ Phase C
    await signInWithPreset(tester, 'teacher');
    await pumpUntil(tester, classCard, timeout: _long);
    await tester.tap(classCard);
    await pumpUntil(tester, composer, timeout: _long);
    // The composer is up before GET /messages answers — wait for the thread.
    await pumpUntil(tester, find.text('Hi, I am Alex'), timeout: _long);

    expect(find.text('Hi, I am Alex'), findsOneWidget);
    final Finder persistedReply = find.ancestor(
      of: find.text('Thanks!'),
      matching: find.byType(MessageTile),
    );
    expect(persistedReply, findsOneWidget);
    expect(tester.widget<MessageTile>(persistedReply).isReply, isTrue);
    final String liveIdAgain = messageIdFor(tester, 'Live from the teacher');
    expect(
      scoreOf(tester, liveIdAgain),
      '-1',
      reason: "the student's downvote survived a full sign-out",
    );

    await openMembersDrawer(tester);
    final Finder reactOnlySwitch = find.byKey(const Key('react-only-switch'));
    expect(tester.widget<SwitchListTile>(reactOnlySwitch).value, isTrue);
    await tapWhenReady(tester, reactOnlySwitch);
    await pumpUntilTrue(
      tester,
      () =>
          find
              .descendant(
                of: find.byKey(const Key('chat-mode-chip')),
                matching: find.text('Reactions only'),
              )
              .evaluate()
              .isEmpty,
      describe: 'the mode chip to stop reading "Reactions only"',
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('chat-mode-chip')),
        matching: find.text('Open chat'),
      ),
      findsOneWidget,
    );
    await screenshot(tester, '06_teacher_drawer');
    await closeMembersDrawer(tester);

    final Finder liveTile = find.byKey(ValueKey<String>('message-$liveIdAgain'));
    await tester.ensureVisible(liveTile);
    await tester.longPress(liveTile);
    await tapWhenReady(tester, find.byKey(const Key('delete-confirm')));
    await pumpUntil(
      tester,
      find.descendant(of: liveTile, matching: find.text('Message deleted')),
    );

    await systemBack(tester); // chat -> classes
    await pumpUntil(tester, find.text('My Classes'), timeout: _long);
    await signOut(tester);
    debugPrint('[flow] done');
  }, timeout: const Timeout(Duration(minutes: 15)));
}
