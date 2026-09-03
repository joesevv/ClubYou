import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:google_sign_in/google_sign_in.dart';

import '../config/app_config.dart';
import 'auth_service.dart';

/// Google identity on top of google_sign_in v7.
///
/// ClassChat only needs *authentication* — no Google API scopes — so the
/// authorization half of v7 never runs. What comes back is the account's
/// `idToken`, which the server verifies against the same web client ID.
class GoogleAuthService implements AuthService {
  /// v7 demands exactly one `initialize` per app lifetime, so the future is
  /// memoized. A failed initialize clears it again, otherwise one hiccup would
  /// poison every later attempt.
  static Future<void>? _initialization;

  @override
  Future<String?> signInSilently() async {
    if (!_isSupportedPlatform || kServerClientId.isEmpty) {
      return null;
    }
    try {
      await _ensureInitialized();
      // v7 returns a *nullable Future*: a null future means the platform has no
      // silent path at all, which is not the same as "no account".
      final Future<GoogleSignInAccount?>? attempt = GoogleSignIn.instance
          .attemptLightweightAuthentication();
      if (attempt == null) {
        return null;
      }
      final GoogleSignInAccount? account = await attempt;
      return account?.authentication.idToken;
    } catch (_) {
      // Silent means silent: a failure here is just "no session yet".
      return null;
    }
  }

  @override
  Future<String> signIn() async {
    if (!_isSupportedPlatform) {
      throw AuthUnavailable(
        'Google sign-in works in the Android app. Use developer sign-in here.',
      );
    }
    if (kServerClientId.isEmpty) {
      throw AuthUnavailable(
        "Google sign-in isn't configured yet — follow SETUP_GOOGLE.md, then "
        'pass --dart-define=GOOGLE_SERVER_CLIENT_ID=… or edit '
        'lib/config/app_config.dart.',
      );
    }
    await _ensureInitialized();

    // The user tapped the button, so go straight to the account picker. The
    // lightweight/silent path already ran on the sign-in screen's first frame.
    final GoogleSignInAccount account;
    try {
      account = await GoogleSignIn.instance.authenticate();
    } on GoogleSignInException catch (error) {
      if (error.code == GoogleSignInExceptionCode.canceled) {
        throw AuthCancelled();
      }
      throw AuthUnavailable(_describe(error));
    }

    final String? idToken = account.authentication.idToken;
    if (idToken == null) {
      // Google authenticated the user but issued nothing for a backend, which
      // only happens when initialize() got a bad serverClientId.
      throw AuthUnavailable(
        'Google returned no ID token — the Web client ID (serverClientId) is '
        'missing or wrong. See SETUP_GOOGLE.md.',
      );
    }
    return idToken;
  }

  @override
  Future<void> signOut() async {
    if (!_isSupportedPlatform) {
      return;
    }
    try {
      await GoogleSignIn.instance.signOut();
    } catch (_) {
      // Signing out of a session that never existed is not an error worth
      // stopping the user's sign-out for.
    }
  }

  bool get _isSupportedPlatform => !kIsWeb && Platform.isAndroid;

  Future<void> _ensureInitialized() async {
    final Future<void> pending =
        _initialization ??= GoogleSignIn.instance.initialize(
          serverClientId: kServerClientId,
        );
    try {
      await pending;
    } catch (_) {
      if (identical(_initialization, pending)) {
        _initialization = null;
      }
      rethrow;
    }
  }

  String _describe(GoogleSignInException error) {
    final String? description = error.description;
    if (description != null && description.trim().isNotEmpty) {
      return 'Google sign-in failed: ${description.trim()}';
    }
    return 'Google sign-in failed (${error.code.name}).';
  }
}
