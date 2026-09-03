/// Identity provider. Every method that succeeds hands back a Google **ID
/// token**, which is then exchanged for a ClassChat session token via
/// `POST /auth/google`.
abstract class AuthService {
  /// Returns an ID token if the platform can re-authenticate without any UI,
  /// otherwise null. Never throws for "no account".
  Future<String?> signInSilently();

  /// Interactive sign-in. Throws [AuthCancelled] when the user dismisses the
  /// account picker, or [AuthUnavailable] when it cannot proceed at all.
  Future<String> signIn();

  Future<void> signOut();
}

/// Sign-in cannot proceed, with a message that is safe to show a user.
class AuthUnavailable implements Exception {
  final String message;
  AuthUnavailable(this.message);

  @override
  String toString() => message;
}

/// The user backed out of the account picker. A separate type from
/// [AuthUnavailable] so the UI can stay silent instead of showing an error the
/// user already knows about.
class AuthCancelled implements Exception {
  @override
  String toString() => 'Sign-in was canceled.';
}
