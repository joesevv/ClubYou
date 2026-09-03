/// Join codes are 8 characters, A-Z and 0-9.
final RegExp _kJoinCodePattern = RegExp(r'^[A-Z0-9]{8}$');

/// Pulls an 8-character join code out of either a bare code or the link form
/// `classchat://join?code=XXXXXXXX`. Case-insensitive; returns the code
/// uppercased, or null when there is nothing valid in [raw].
String? parseJoinCode(String raw) {
  final String trimmed = raw.trim();
  if (trimmed.isEmpty) {
    return null;
  }

  // Link form. Uri.parse tolerates the custom scheme.
  if (trimmed.toLowerCase().startsWith('classchat://')) {
    final Uri? uri = Uri.tryParse(trimmed);
    final String? code = uri?.queryParameters['code'];
    if (code == null) {
      return null;
    }
    final String upper = code.trim().toUpperCase();
    return _kJoinCodePattern.hasMatch(upper) ? upper : null;
  }

  final String upper = trimmed.toUpperCase();
  return _kJoinCodePattern.hasMatch(upper) ? upper : null;
}

/// The link form of a join code. The QR on the class screen holds the bare
/// code, but [parseJoinCode] still accepts this form when it is pasted in.
String joinCodeUri(String code) => 'classchat://join?code=$code';
