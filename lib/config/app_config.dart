/// Base URL of the ClassChat server. 10.0.2.2 is the Android emulator's alias
/// for the host machine.
///
/// Override at build/run time:
///   flutter run --dart-define=API_BASE_URL=http://192.168.1.42:8080
const String kApiBaseUrl = String.fromEnvironment(
  'API_BASE_URL',
  defaultValue: 'http://10.0.2.2:8080',
);

/// The owner's Google **Web** OAuth client, from the same Google Cloud project
/// (`Email Triage`) as the email-triage app — see SETUP_GOOGLE.md. A client ID
/// is a public identifier, not a secret, so it lives in the repo the way the
/// email app's `lib/config/oauth_config.dart` does.
const String _kDefaultServerClientId =
    '719264847608-57v8h95aq2i7fkaquslc4h1nprcg78jq.apps.googleusercontent.com';

/// Google WEB OAuth client ID (google_sign_in v7 `serverClientId`). Empty =
/// Google sign-in disabled in the UI. Must be identical to `GOOGLE_CLIENT_ID`
/// in `server/.env`. Override without editing the file:
///   --dart-define=GOOGLE_SERVER_CLIENT_ID=…apps.googleusercontent.com
const String kServerClientId = String.fromEnvironment(
  'GOOGLE_SERVER_CLIENT_ID',
  defaultValue: _kDefaultServerClientId,
);

/// The WebSocket endpoint, derived from [kApiBaseUrl]: http→ws, https→wss,
/// path `/ws`. Any query/fragment on the base URL is dropped.
String webSocketUrlFrom(String baseUrl) {
  final Uri base = Uri.parse(baseUrl);
  final String scheme = base.scheme == 'https' ? 'wss' : 'ws';
  // The base URL may carry a path prefix (e.g. http://host/api); keep it and
  // hang /ws off the end.
  final String prefix = base.path.replaceAll(RegExp(r'/+$'), '');
  return base
      .replace(scheme: scheme, path: '$prefix/ws', query: null, fragment: null)
      .toString();
}

/// The live WebSocket URL for this build.
String get kWebSocketUrl => webSocketUrlFrom(kApiBaseUrl);

/// The eight class colours offered on the "Create class" screen. Sent to the
/// server as the `color` field ("#RRGGBB").
const List<String> kClassPalette = <String>[
  '#1E88E5', // blue
  '#43A047', // green
  '#FB8C00', // orange
  '#8E24AA', // purple
  '#E53935', // red
  '#00897B', // teal
  '#3949AB', // indigo
  '#6D4C41', // brown
];
