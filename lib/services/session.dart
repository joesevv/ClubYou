import '../models/user.dart';

/// The signed-in session: a ClassChat bearer token plus who it belongs to.
///
/// Deliberately **not persisted**. On a cold start we silently re-authenticate
/// with Google and exchange a fresh idToken, the same way the email-triage app
/// does — nothing sensitive ever touches disk.
class Session {
  final String token;
  final User user;

  const Session({required this.token, required this.user});
}
