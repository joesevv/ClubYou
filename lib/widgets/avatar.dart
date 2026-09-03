import 'package:flutter/material.dart';

import '../util/colors.dart';

/// Circle avatar that shows the person's Google picture when there is one and
/// falls back to their initials. Kept in one place so members, message tiles
/// and the app bar all look the same.
class Avatar extends StatelessWidget {
  final String name;
  final String? pictureUrl;
  final double radius;

  const Avatar({
    super.key,
    required this.name,
    required this.pictureUrl,
    this.radius = 18,
  });

  /// "Alex Chen" → "AC", "Ms. Rivera" → "MR", "" → "?".
  static String initialsOf(String name) {
    final List<String> words = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((String w) => w.isNotEmpty)
        .toList();
    if (words.isEmpty) {
      return '?';
    }
    if (words.length == 1) {
      return words.first[0].toUpperCase();
    }
    return (words.first[0] + words.last[0]).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final String? url = pictureUrl;
    return CircleAvatar(
      radius: radius,
      backgroundColor: scheme.primaryContainer,
      foregroundImage: (url == null || url.isEmpty)
          ? null
          : NetworkImage(url),
      child: Text(
        initialsOf(name),
        style: TextStyle(
          fontSize: radius * 0.8,
          fontWeight: FontWeight.w600,
          color: scheme.onPrimaryContainer,
        ),
      ),
    );
  }
}

/// The small "Teacher" pill shown next to a teacher's name.
class TeacherBadge extends StatelessWidget {
  const TeacherBadge({super.key});

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        'Teacher',
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: scheme.onSecondaryContainer,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

/// The muted caption style used for timestamps and secondary lines.
TextStyle? mutedCaption(BuildContext context) =>
    Theme.of(context).textTheme.bodySmall?.copyWith(
      color: ClassChatColors.mutedText,
    );
