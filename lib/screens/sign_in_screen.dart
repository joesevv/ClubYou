import 'package:flutter/material.dart';

import '../config/app_config.dart';
import '../models/user.dart';
import '../services/auth_service.dart';
import '../services/class_chat_api.dart';
import '../services/locator.dart';
import '../services/session.dart';
import '../util/colors.dart';
import '../home_screen.dart';

/// A one-tap developer identity offered when the server reports
/// `devLogin: true`.
class _DevPreset {
  final String key;
  final String label;
  final String name;
  final String email;
  final String role;

  const _DevPreset({
    required this.key,
    required this.label,
    required this.name,
    required this.email,
    required this.role,
  });
}

const List<_DevPreset> _kDevPresets = <_DevPreset>[
  _DevPreset(
    key: 'teacher',
    label: 'Teacher — Ms. Rivera',
    name: 'Ms. Rivera',
    email: 'teacher@example.com',
    role: 'teacher',
  ),
  _DevPreset(
    key: 'student',
    label: 'Student — Alex Chen',
    name: 'Alex Chen',
    email: 'alex@example.com',
    role: 'student',
  ),
];

/// Entry point: Google sign-in when it is configured, developer sign-in when
/// the server allows it, and a clear "can't reach the server" state otherwise.
class SignInScreen extends StatefulWidget {
  /// The Google **Web** client ID this build signs in with. Defaults to the
  /// compile-time [kServerClientId]; widget tests pass their own so they can
  /// exercise both the configured and the unconfigured screen.
  final String serverClientId;

  const SignInScreen({super.key, this.serverClientId = kServerClientId});

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  final TextEditingController _name = TextEditingController();
  final TextEditingController _email = TextEditingController();

  bool _checking = true;
  bool _busy = false;
  bool _signingInSilently = false;
  bool _devLogin = false;
  String? _healthError;
  String? _error;
  String _role = 'student';
  bool _showCustom = false;

  @override
  void initState() {
    super.initState();
    _checkHealth();
  }

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    super.dispose();
  }

  Future<void> _checkHealth() async {
    setState(() {
      _checking = true;
      _healthError = null;
      _error = null;
    });
    try {
      final HealthInfo health = await Services.api.health();
      if (!mounted) {
        return;
      }
      setState(() {
        _devLogin = health.devLogin;
        _checking = false;
      });
      if (widget.serverClientId.isNotEmpty) {
        await _trySilentGoogle();
      }
    } on ApiException catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _checking = false;
        _healthError = error.message;
      });
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _checking = false;
        _healthError = '$error';
      });
    }
  }

  /// Cold start with a Google account already on the device: exchange a fresh
  /// idToken without showing any UI. Failure here is silent by design.
  Future<void> _trySilentGoogle() async {
    setState(() => _signingInSilently = true);
    try {
      final String? idToken = await Services.auth.signInSilently();
      if (idToken == null || !mounted) {
        return;
      }
      final AuthResult result = await Services.api.authGoogle(idToken);
      _enterApp(result);
    } on ApiException {
      // Server rejected the token (or Google isn't configured server-side).
      // Leave the user on the sign-in screen, developer card intact.
    } catch (_) {
      // Silent means silent.
    } finally {
      if (mounted) {
        setState(() => _signingInSilently = false);
      }
    }
  }

  Future<void> _googleSignIn() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final String idToken = await Services.auth.signIn();
      final AuthResult result = await Services.api.authGoogle(idToken);
      _enterApp(result);
    } on AuthCancelled {
      // The user dismissed the account picker; they know they did.
    } on AuthUnavailable catch (error) {
      _showError(error.message);
    } on ApiException catch (error) {
      _showError(_googleFailureText(error));
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  /// Turns a `POST /auth/google` failure into copy that names the file to fix,
  /// because every one of these is a configuration mismatch.
  String _googleFailureText(ApiException error) {
    if (error.isNetworkFailure) {
      return error.message;
    }
    if (error.status == 503 || error.code == 'GOOGLE_NOT_CONFIGURED') {
      return 'The server has no GOOGLE_CLIENT_ID set (server/.env).';
    }
    if (error.status == 401) {
      return 'The server rejected the Google token — GOOGLE_CLIENT_ID in '
          "server/.env must match the app's Web client ID.";
    }
    return error.message;
  }

  Future<void> _devSignIn({
    required String name,
    required String email,
    required String role,
  }) async {
    if (name.trim().isEmpty || email.trim().isEmpty) {
      _showError('Name and email are both required.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final AuthResult result = await Services.api.authDev(
        email: email.trim(),
        name: name.trim(),
        role: role,
      );
      _enterApp(result);
    } on ApiException catch (error) {
      _showError(
        error.status == 404
            ? 'Developer sign-in is switched off on the server.'
            : error.message,
      );
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  void _enterApp(AuthResult result) {
    final User user = result.user;
    Services.session = Session(token: result.token, user: user);
    Services.api.token = result.token;
    if (!mounted) {
      return;
    }
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => const HomeScreen(),
      ),
    );
  }

  void _showError(String message) {
    if (!mounted) {
      return;
    }
    setState(() => _error = message);
  }

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  const Icon(
                    Icons.school,
                    size: 56,
                    color: ClassChatColors.seed,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'ClubYou',
                    textAlign: TextAlign.center,
                    style: text.headlineMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'One place for every class conversation.',
                    textAlign: TextAlign.center,
                    style: text.bodyMedium?.copyWith(
                      color: ClassChatColors.mutedText,
                    ),
                  ),
                  const SizedBox(height: 28),
                  if (_checking)
                    const Center(child: CircularProgressIndicator())
                  else if (_healthError != null)
                    _ServerUnreachable(
                      message: _healthError!,
                      onRetry: _checkHealth,
                    )
                  else ...<Widget>[
                    if (_signingInSilently) const _SigningIn(),
                    if (widget.serverClientId.isNotEmpty)
                      FilledButton.icon(
                        key: const Key('signin-google'),
                        onPressed: (_busy || _signingInSilently)
                            ? null
                            : _googleSignIn,
                        icon: const Icon(Icons.account_circle),
                        label: const Text('Sign in with Google'),
                      )
                    else
                      const _GoogleDisabledHint(),
                    if (_error != null) _SignInError(message: _error!),
                    if (_devLogin) ...<Widget>[
                      const SizedBox(height: 20),
                      _developerCard(context),
                    ],
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _developerCard(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return Card(
      key: const Key('signin-dev-card'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                const Icon(Icons.construction, size: 18),
                const SizedBox(width: 8),
                Text(
                  'Developer sign-in',
                  style: text.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'This server allows test accounts. No Google setup needed.',
              style: text.bodySmall?.copyWith(color: ClassChatColors.mutedText),
            ),
            const SizedBox(height: 12),
            for (final _DevPreset preset in _kDevPresets)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: OutlinedButton(
                  key: Key('signin-preset-${preset.key}'),
                  onPressed: _busy
                      ? null
                      : () => _devSignIn(
                          name: preset.name,
                          email: preset.email,
                          role: preset.role,
                        ),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text('${preset.label} <${preset.email}>'),
                  ),
                ),
              ),
            TextButton(
              key: const Key('signin-custom-toggle'),
              onPressed: () => setState(() => _showCustom = !_showCustom),
              child: Text(_showCustom ? 'Hide custom' : 'Use a custom account'),
            ),
            if (_showCustom) ...<Widget>[
              TextField(
                key: const Key('signin-custom-name'),
                controller: _name,
                decoration: const InputDecoration(labelText: 'Name'),
                textInputAction: TextInputAction.next,
              ),
              const SizedBox(height: 8),
              TextField(
                key: const Key('signin-custom-email'),
                controller: _email,
                decoration: const InputDecoration(labelText: 'Email'),
                keyboardType: TextInputType.emailAddress,
              ),
              const SizedBox(height: 12),
              SegmentedButton<String>(
                key: const Key('signin-custom-role'),
                segments: const <ButtonSegment<String>>[
                  ButtonSegment<String>(
                    value: 'student',
                    label: Text('Student'),
                  ),
                  ButtonSegment<String>(
                    value: 'teacher',
                    label: Text('Teacher'),
                  ),
                ],
                selected: <String>{_role},
                onSelectionChanged: (Set<String> selection) =>
                    setState(() => _role = selection.first),
              ),
              const SizedBox(height: 12),
              FilledButton(
                key: const Key('signin-dev-submit'),
                onPressed: _busy
                    ? null
                    : () => _devSignIn(
                        name: _name.text,
                        email: _email.text,
                        role: _role,
                      ),
                child: const Text('Developer sign-in'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ServerUnreachable extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const _ServerUnreachable({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return Card(
      key: const Key('signin-server-error'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(
                  Icons.cloud_off,
                  color: Theme.of(context).colorScheme.error,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    "Can't reach the ClubYou server",
                    style: text.titleMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(message, style: text.bodySmall),
            const SizedBox(height: 4),
            SelectableText(
              kApiBaseUrl,
              style: text.bodySmall?.copyWith(
                fontFamily: 'monospace',
                color: ClassChatColors.mutedText,
              ),
            ),
            const SizedBox(height: 12),
            FilledButton(
              key: const Key('signin-retry'),
              onPressed: onRetry,
              child: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }
}

/// The first-frame silent re-authentication. It must never look like a blocked
/// screen — the developer card stays live underneath it.
class _SigningIn extends StatelessWidget {
  const _SigningIn();

  @override
  Widget build(BuildContext context) => Padding(
    key: const Key('signin-silent'),
    padding: const EdgeInsets.only(bottom: 12),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        const SizedBox(
          width: 14,
          height: 14,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
        const SizedBox(width: 8),
        Text(
          'Signing you in…',
          style: Theme.of(
            context,
          ).textTheme.bodySmall?.copyWith(color: ClassChatColors.mutedText),
        ),
      ],
    ),
  );
}

/// Whatever went wrong with the last sign-in attempt, shown in place instead of
/// in a snackbar so a configuration message can be read twice.
class _SignInError extends StatelessWidget {
  final String message;

  const _SignInError({required this.message});

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    return Padding(
      key: const Key('signin-error'),
      padding: const EdgeInsets.only(top: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(Icons.error_outline, size: 18, color: colors.error),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: colors.error),
            ),
          ),
        ],
      ),
    );
  }
}

class _GoogleDisabledHint extends StatelessWidget {
  const _GoogleDisabledHint();

  @override
  Widget build(BuildContext context) => Container(
    key: const Key('signin-google-disabled'),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      border: Border.all(color: ClassChatColors.border),
      borderRadius: ClassChatShape.borderRadius,
    ),
    child: Text(
      'Google sign-in is off in this build — no GOOGLE_SERVER_CLIENT_ID was '
      'set. See SETUP_GOOGLE.md.',
      style: Theme.of(
        context,
      ).textTheme.bodySmall?.copyWith(color: ClassChatColors.mutedText),
    ),
  );
}
