import 'package:clubyou/home_screen.dart';
import 'package:clubyou/screens/sign_in_screen.dart';
import 'package:clubyou/services/auth_service.dart';
import 'package:clubyou/services/class_chat_api.dart';
import 'package:clubyou/services/fakes.dart';
import 'package:clubyou/services/locator.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late FakeClassChatApi api;

  /// Stands in for a real Web client ID. Injected through the widget rather
  /// than a --dart-define so one test run can cover both states.
  const String clientId = 'test-web-client.apps.googleusercontent.com';

  setUp(() {
    api = FakeClassChatApi();
    Services.api = api;
    Services.auth = FakeAuthService();
    Services.session = null;
  });

  tearDown(() async => Services.clearSession());

  /// [serverClientId] defaults to empty, i.e. a build with Google sign-in
  /// switched off; pass [clientId] for the configured build.
  Future<void> pumpSignIn(
    WidgetTester tester, {
    String serverClientId = '',
  }) async {
    await tester.pumpWidget(
      MaterialApp(home: SignInScreen(serverClientId: serverClientId)),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('devLogin:true shows the developer card and both presets', (
    WidgetTester tester,
  ) async {
    await pumpSignIn(tester);

    expect(find.byKey(const Key('signin-dev-card')), findsOneWidget);
    expect(find.byKey(const Key('signin-preset-teacher')), findsOneWidget);
    expect(find.byKey(const Key('signin-preset-student')), findsOneWidget);
    expect(find.textContaining('Ms. Rivera'), findsOneWidget);
    expect(find.textContaining('teacher@example.com'), findsOneWidget);
    expect(find.textContaining('alex@example.com'), findsOneWidget);
    expect(api.calls, contains('GET /health'));
  });

  testWidgets('devLogin:false hides the developer card', (
    WidgetTester tester,
  ) async {
    api.devLogin = false;
    await pumpSignIn(tester);

    expect(find.byKey(const Key('signin-dev-card')), findsNothing);
  });

  testWidgets('with no GOOGLE_SERVER_CLIENT_ID the Google button is replaced '
      'by a hint', (WidgetTester tester) async {
    await pumpSignIn(tester);

    expect(find.byKey(const Key('signin-google')), findsNothing);
    expect(find.byKey(const Key('signin-google-disabled')), findsOneWidget);
  });

  testWidgets('tapping the Teacher preset signs in and opens HomeScreen', (
    WidgetTester tester,
  ) async {
    await pumpSignIn(tester);

    await tester.tap(find.byKey(const Key('signin-preset-teacher')));
    await tester.pumpAndSettle();

    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.byType(SignInScreen), findsNothing);
    expect(api.calls, contains('POST /auth/dev'));
    expect(Services.session?.user.email, 'teacher@example.com');
    expect(Services.session?.user.role, 'teacher');
    expect(api.lastToken, 'fake-token');
  });

  testWidgets('an unreachable server shows the base URL and a Retry button', (
    WidgetTester tester,
  ) async {
    api.healthFailure = ApiException(
      'NETWORK',
      0,
      "Can't reach the ClubYou server at http://10.0.2.2:8080.",
    );
    await pumpSignIn(tester);

    expect(find.byKey(const Key('signin-server-error')), findsOneWidget);
    expect(find.text('http://10.0.2.2:8080'), findsOneWidget);

    // Retry re-runs the health check; clear the failure first.
    api.healthFailure = null;
    await tester.tap(find.byKey(const Key('signin-retry')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('signin-server-error')), findsNothing);
    expect(find.byKey(const Key('signin-dev-card')), findsOneWidget);
  });

  testWidgets('the custom account form posts the typed values', (
    WidgetTester tester,
  ) async {
    await pumpSignIn(tester);

    await tester.tap(find.byKey(const Key('signin-custom-toggle')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('signin-custom-name')),
      'Sam Patel',
    );
    await tester.enterText(
      find.byKey(const Key('signin-custom-email')),
      'sam@example.com',
    );
    // The card outgrows the 800x600 test surface once the custom form opens.
    await tester.ensureVisible(find.byKey(const Key('signin-dev-submit')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('signin-dev-submit')));
    await tester.pumpAndSettle();

    expect(Services.session?.user.name, 'Sam Patel');
    expect(Services.session?.user.email, 'sam@example.com');
    expect(Services.session?.user.role, 'student');
  });

  testWidgets('with a client ID the Google button signs in and opens HomeScreen', (
    WidgetTester tester,
  ) async {
    await pumpSignIn(tester, serverClientId: clientId);

    expect(find.byKey(const Key('signin-google')), findsOneWidget);
    expect(find.byKey(const Key('signin-google-disabled')), findsNothing);

    await tester.tap(find.byKey(const Key('signin-google')));
    await tester.pumpAndSettle();

    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.byType(SignInScreen), findsNothing);
    expect(api.calls, contains('POST /auth/google'));
    expect(api.lastGoogleIdToken, 'fake-id-token');
    expect(Services.session?.user.email, 'google@example.com');
    expect(api.lastToken, 'fake-token');
  });

  testWidgets('a 401 from /auth/google explains the client-ID mismatch', (
    WidgetTester tester,
  ) async {
    api.authGoogleFailure = ApiException(
      'UNAUTHORIZED',
      401,
      'Google ID token could not be verified',
    );
    await pumpSignIn(tester, serverClientId: clientId);

    await tester.tap(find.byKey(const Key('signin-google')));
    await tester.pumpAndSettle();

    expect(find.byType(SignInScreen), findsOneWidget);
    expect(find.byKey(const Key('signin-error')), findsOneWidget);
    expect(
      find.textContaining('GOOGLE_CLIENT_ID in server/.env must match'),
      findsOneWidget,
    );
  });

  testWidgets('a 503 from /auth/google says the server has no client ID', (
    WidgetTester tester,
  ) async {
    api.authGoogleFailure = ApiException(
      'GOOGLE_NOT_CONFIGURED',
      503,
      'Google sign-in is not configured on this server',
    );
    await pumpSignIn(tester, serverClientId: clientId);

    await tester.tap(find.byKey(const Key('signin-google')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('signin-error')), findsOneWidget);
    expect(
      find.textContaining('The server has no GOOGLE_CLIENT_ID set'),
      findsOneWidget,
    );
  });

  testWidgets('a cancelled account picker says nothing at all', (
    WidgetTester tester,
  ) async {
    Services.auth = FakeAuthService(signInFailure: AuthCancelled());
    await pumpSignIn(tester, serverClientId: clientId);

    await tester.tap(find.byKey(const Key('signin-google')));
    await tester.pumpAndSettle();

    expect(find.byType(SignInScreen), findsOneWidget);
    expect(find.byKey(const Key('signin-error')), findsNothing);
    expect(api.calls, isNot(contains('POST /auth/google')));
  });

  testWidgets('a silent sign-in on the first frame goes straight to HomeScreen', (
    WidgetTester tester,
  ) async {
    Services.auth = FakeAuthService(silentIdToken: 'silent-id-token');
    await pumpSignIn(tester, serverClientId: clientId);

    expect(find.byType(HomeScreen), findsOneWidget);
    expect(api.lastGoogleIdToken, 'silent-id-token');
    expect(Services.session?.user.email, 'google@example.com');
  });

  testWidgets('a failed silent sign-in leaves the developer card usable', (
    WidgetTester tester,
  ) async {
    Services.auth = FakeAuthService(silentIdToken: 'stale-id-token');
    api.authGoogleFailure = ApiException(
      'UNAUTHORIZED',
      401,
      'Google ID token could not be verified',
    );
    await pumpSignIn(tester, serverClientId: clientId);

    expect(find.byType(SignInScreen), findsOneWidget);
    expect(find.byKey(const Key('signin-silent')), findsNothing);
    expect(find.byKey(const Key('signin-dev-card')), findsOneWidget);
    // Silent failures stay silent.
    expect(find.byKey(const Key('signin-error')), findsNothing);

    await tester.tap(find.byKey(const Key('signin-preset-teacher')));
    await tester.pumpAndSettle();
    expect(find.byType(HomeScreen), findsOneWidget);
  });
}
