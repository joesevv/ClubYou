import 'package:flutter/material.dart';

import '../util/colors.dart';

/// The wrapper that makes an announcement unmissable in the stream: an accent
/// left border, a tinted fill, and a campaign icon with the word
/// "Announcement".
class AnnouncementCard extends StatelessWidget {
  final Widget child;

  const AnnouncementCard({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    const Color accent = ClassChatColors.announcement;
    return Container(
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.06),
        border: const Border(left: BorderSide(color: accent, width: 4)),
        borderRadius: const BorderRadius.only(
          topRight: Radius.circular(ClassChatShape.radius),
          bottomRight: Radius.circular(ClassChatShape.radius),
        ),
      ),
      padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Icon(Icons.campaign, size: 16, color: accent),
              const SizedBox(width: 6),
              Text(
                'Announcement',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: accent,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.4,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          child,
        ],
      ),
    );
  }
}
