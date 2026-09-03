// A smoke test for the whole app: with a fake server that reports
// `devLogin: true`, MyApp must boot to the sign-in screen and offer the
// developer sign-in card.
//
// To perform an interaction with a widget in this test, use the WidgetTester
// utility in the flutter_test package.

import 'package:clubyou/main.dart';
import 'package:clubyou/screens/sign_in_screen.dart';
import 'package:clubyou/services/fakes.dart';
import 'package:clubyou/services/locator.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  tearDown(() async => Services.clearSession());

  testWidgets('the app boots to the sign-in screen with developer sign-in', (
    WidgetTester tester,
  ) async {
    Services.api = FakeClassChatApi(devLogin: true);
    Services.auth = FakeAuthService();

    await tester.pumpWidget(const MyApp());
    await tester.pumpAndSettle();

    expect(find.byType(SignInScreen), findsOneWidget);
    expect(find.byKey(const Key('signin-dev-card')), findsOneWidget);
    expect(find.byKey(const Key('signin-preset-teacher')), findsOneWidget);
    expect(find.byKey(const Key('signin-preset-student')), findsOneWidget);
  });
}
