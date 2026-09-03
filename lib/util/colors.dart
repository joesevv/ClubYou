import 'package:flutter/material.dart';

/// The colour and shape tokens the chat screens draw with. Kept out of
/// `main.dart` on purpose: the app's `ThemeData` stays exactly as it was, these
/// are only the few fixed accents (announcement orange, vote green/red) that a
/// seeded scheme does not give us.
class ClassChatColors {
  const ClassChatColors._();

  /// Accent used where a screen wants a fixed blue rather than a theme colour.
  static const Color seed = Color(0xFF1A73E8);
  static const Color announcement = Color(0xFFE37400);
  static const Color upvote = Color(0xFF188038);
  static const Color downvote = Color(0xFFC5221F);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color mutedText = Color(0xFF5F6368);
  static const Color border = Color(0xFFDADCE0);
}

/// Corner radius and hairline border shared by the cards and the composer.
class ClassChatShape {
  const ClassChatShape._();

  static const double radius = 12;
  static const BorderRadius borderRadius = BorderRadius.all(
    Radius.circular(radius),
  );
  static const RoundedRectangleBorder rounded = RoundedRectangleBorder(
    borderRadius: borderRadius,
  );
  static const BorderSide hairline = BorderSide(
    color: ClassChatColors.border,
    width: 1,
  );
}

/// Parses a contract colour ("#RRGGBB") into a [Color], falling back to the
/// seed for anything unparseable rather than throwing in a build method.
Color classColor(String hex) {
  final String cleaned = hex.replaceFirst('#', '').trim();
  if (cleaned.length != 6) {
    return ClassChatColors.seed;
  }
  final int? value = int.tryParse(cleaned, radix: 16);
  return value == null ? ClassChatColors.seed : Color(0xFF000000 | value);
}

/// White or near-black text, whichever survives on [background].
Color onClassColor(Color background) => background.computeLuminance() > 0.55
    ? const Color(0xFF202124)
    : Colors.white;
