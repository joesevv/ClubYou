import 'package:clubyou/class_model.dart';
import 'package:clubyou/screens/join_class_screen.dart';
import 'package:clubyou/services/class_chat_api.dart';
import 'package:clubyou/services/fakes.dart';
import 'package:clubyou/services/locator.dart';
import 'package:clubyou/services/session.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_data.dart';

/// [FakeClassChatApi] records the route but not the code, and always succeeds
/// unless the code is already one of its classes — this remembers what was
/// sent and can be told to fail the way the server does.
class _JoinRecordingApi extends FakeClassChatApi {
  _JoinRecordingApi({super.currentUser});

  final List<String> joinedCodes = <String>[];

  /// Set to make [joinClass] throw instead of joining.
  ApiException? joinFailure;

  @override
  Future<ClassModel> joinClass(String code) async {
    joinedCodes.add(code);
    final ApiException? failure = joinFailure;
    if (failure != null) {
      calls.add('POST /classes/join');
      throw failure;
    }
    return super.joinClass(code);
  }
}

void main() {
  late _JoinRecordingApi api;

  setUp(() {
    api = _JoinRecordingApi(currentUser: user(id: 'u2', role: 'student'));
    Services.api = api;
    Services.auth = FakeAuthService();
    Services.session = Session(token: 'tok', user: api.currentUser!);
  });

  tearDown(() async => Services.clearSession());

  /// Pushes the screen the way the home screen does, so a pop can be observed.
  /// [popped] holds whatever the screen popped with once it is gone.
  Future<ValueNotifier<ClassModel?>> pumpJoin(WidgetTester tester) async {
    final ValueNotifier<ClassModel?> popped = ValueNotifier<ClassModel?>(null);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (BuildContext context) => TextButton(
              key: const Key('open-join'),
              onPressed: () async {
                popped.value = await Navigator.of(context).push<ClassModel>(
                  MaterialPageRoute<ClassModel>(
                    builder: (BuildContext _) => const JoinClassScreen(),
                  ),
                );
              },
              child: const Text('Open join'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('open-join')));
    await tester.pumpAndSettle();
    return popped;
  }

  testWidgets('the screen is a code field and a Join button, with no scanner', (
    WidgetTester tester,
  ) async {
    await pumpJoin(tester);

    expect(find.byKey(const Key('join-code-field')), findsOneWidget);
    expect(find.byKey(const Key('join-submit')), findsOneWidget);
    expect(find.text('Join'), findsOneWidget);
    expect(
      find.textContaining('8-character class code'),
      findsOneWidget,
      reason: 'the screen explains where the code comes from',
    );

    // The scanner preview and its permission-denied message are gone.
    expect(find.byKey(const Key('join-scanner')), findsNothing);
    expect(find.byKey(const Key('join-scanner-error')), findsNothing);
    expect(find.byKey(const Key('join-error')), findsNothing);
  });

  testWidgets('a lowercase code is sent uppercase and the screen pops', (
    WidgetTester tester,
  ) async {
    final ValueNotifier<ClassModel?> popped = await pumpJoin(tester);

    await tester.enterText(
      find.byKey(const Key('join-code-field')),
      'abcd2345',
    );
    await tester.pump();
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('join-code-field')))
          .controller
          ?.text,
      'ABCD2345',
      reason: 'the field itself uppercases what is typed',
    );

    await tester.tap(find.byKey(const Key('join-submit')));
    await tester.pumpAndSettle();

    expect(api.joinedCodes, <String>['ABCD2345']);
    expect(api.calls, contains('POST /classes/join'));
    expect(
      find.byType(JoinClassScreen),
      findsNothing,
      reason: 'a successful join leaves the screen',
    );
    expect(popped.value?.name, 'Joined Class');
  });

  testWidgets('INVALID_JOIN_CODE keeps the screen and shows the error', (
    WidgetTester tester,
  ) async {
    api.joinFailure = ApiException('INVALID_JOIN_CODE', 404, 'Bad code.');
    final ValueNotifier<ClassModel?> popped = await pumpJoin(tester);

    await tester.enterText(
      find.byKey(const Key('join-code-field')),
      'ZZ99YY88',
    );
    await tester.tap(find.byKey(const Key('join-submit')));
    await tester.pumpAndSettle();

    expect(api.joinedCodes, <String>['ZZ99YY88']);
    expect(find.byKey(const Key('join-error')), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const Key('join-error'))).data,
      'No class has that code. Check it and retry.',
    );
    expect(find.byType(JoinClassScreen), findsOneWidget);
    expect(popped.value, isNull);
  });

  testWidgets('a short code never reaches the api', (
    WidgetTester tester,
  ) async {
    await pumpJoin(tester);

    await tester.enterText(find.byKey(const Key('join-code-field')), 'ABC');
    await tester.tap(find.byKey(const Key('join-submit')));
    await tester.pumpAndSettle();

    expect(api.joinedCodes, isEmpty);
    expect(
      tester.widget<Text>(find.byKey(const Key('join-error'))).data,
      'That is not a valid 8-character join code.',
    );
  });
}
