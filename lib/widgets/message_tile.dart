import 'package:flutter/material.dart';

import '../models/message.dart';
import '../util/colors.dart';
import '../util/time_format.dart';
import 'announcement_card.dart';
import 'avatar.dart';

/// One message: avatar, author, relative time, body and the vote column.
/// Replies reuse the same tile with [isReply] set, which indents it and drops
/// the "Reply" action (the contract forbids reply-to-reply).
class MessageTile extends StatelessWidget {
  final Message message;

  /// Drives whether "Delete" is offered on long-press.
  final bool canDelete;
  final bool isReply;

  /// -1, 0 or 1. Tapping the arrow that is already active sends 0.
  final ValueChanged<int> onVote;
  final VoidCallback? onReply;
  final VoidCallback? onDelete;

  const MessageTile({
    super.key,
    required this.message,
    required this.canDelete,
    required this.onVote,
    this.isReply = false,
    this.onReply,
    this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final Widget content = _content(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(isReply ? 40 : 8, 4, 8, 4),
      child: InkWell(
        key: ValueKey<String>('message-${message.id}'),
        borderRadius: ClassChatShape.borderRadius,
        onLongPress: canDelete && !message.isDeleted ? onDelete : null,
        child: message.isAnnouncement
            ? AnnouncementCard(child: content)
            : Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 4,
                  vertical: 4,
                ),
                child: content,
              ),
      ),
    );
  }

  Widget _content(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Avatar(
          name: message.author.name,
          pictureUrl: message.author.pictureUrl,
          radius: isReply ? 13 : 16,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Flexible(
                    child: Text(
                      message.author.name,
                      overflow: TextOverflow.ellipsis,
                      style: text.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (message.author.isTeacher) ...<Widget>[
                    const SizedBox(width: 6),
                    const TeacherBadge(),
                  ],
                  const SizedBox(width: 6),
                  Text(relativeTime(message.createdAt), style: mutedCaption(context)),
                ],
              ),
              const SizedBox(height: 2),
              if (message.isDeleted)
                Text(
                  'Message deleted',
                  style: text.bodyMedium?.copyWith(
                    fontStyle: FontStyle.italic,
                    color: ClassChatColors.mutedText,
                  ),
                )
              else
                Text(message.body, style: text.bodyMedium),
              if (!isReply && onReply != null && !message.isDeleted)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    key: ValueKey<String>('reply-${message.id}'),
                    onPressed: onReply,
                    icon: const Icon(Icons.reply, size: 16),
                    label: const Text('Reply'),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      minimumSize: const Size(0, 30),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(width: 4),
        _VoteColumn(message: message, onVote: onVote),
      ],
    );
  }
}

class _VoteColumn extends StatelessWidget {
  final Message message;
  final ValueChanged<int> onVote;

  const _VoteColumn({required this.message, required this.onVote});

  @override
  Widget build(BuildContext context) {
    final bool up = message.myVote == 1;
    final bool down = message.myVote == -1;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        IconButton(
          key: ValueKey<String>('upvote-${message.id}'),
          tooltip: 'Upvote',
          onPressed: () => onVote(up ? 0 : 1),
          iconSize: 20,
          visualDensity: VisualDensity.compact,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 32, minHeight: 28),
          icon: Icon(
            Icons.arrow_upward,
            color: up ? ClassChatColors.upvote : ClassChatColors.mutedText,
          ),
        ),
        Text(
          '${message.score}',
          key: ValueKey<String>('score-${message.id}'),
          style: Theme.of(context).textTheme.labelMedium?.copyWith(
            fontWeight: FontWeight.w700,
            color: up
                ? ClassChatColors.upvote
                : down
                ? ClassChatColors.downvote
                : ClassChatColors.mutedText,
          ),
        ),
        IconButton(
          key: ValueKey<String>('downvote-${message.id}'),
          tooltip: 'Downvote',
          onPressed: () => onVote(down ? 0 : -1),
          iconSize: 20,
          visualDensity: VisualDensity.compact,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 32, minHeight: 28),
          icon: Icon(
            Icons.arrow_downward,
            color: down ? ClassChatColors.downvote : ClassChatColors.mutedText,
          ),
        ),
      ],
    );
  }
}
