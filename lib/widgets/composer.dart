import 'package:flutter/material.dart';

import '../models/message.dart';
import '../util/colors.dart';

/// The bottom bar: reply chip, text field, optional "Announce" toggle, send.
///
/// It owns the text controller and the announce flag; the parent owns
/// [replyingTo] because a "Reply" tap starts up in the message list.
class Composer extends StatefulWidget {
  /// False for students in a react-only class — the field goes read-only and
  /// [disabledHint] is shown instead.
  final bool enabled;
  final String? disabledHint;

  /// Teachers only: shows the campaign toggle that switches kind to
  /// "announcement".
  final bool canAnnounce;

  final Message? replyingTo;
  final VoidCallback? onCancelReply;

  /// kind is "message" or "announcement".
  final void Function(String body, String kind) onSend;

  final bool sending;

  const Composer({
    super.key,
    required this.enabled,
    required this.canAnnounce,
    required this.onSend,
    this.disabledHint,
    this.replyingTo,
    this.onCancelReply,
    this.sending = false,
  });

  @override
  State<Composer> createState() => _ComposerState();
}

class _ComposerState extends State<Composer> {
  final TextEditingController _controller = TextEditingController();
  bool _announce = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(Composer oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Announcements cannot be replies (400 from the server), so entering reply
    // mode drops the announce flag.
    if (widget.replyingTo != null && _announce) {
      _announce = false;
    }
  }

  void _send() {
    final String body = _controller.text.trim();
    if (body.isEmpty || !widget.enabled || widget.sending) {
      return;
    }
    widget.onSend(body, _announce ? 'announcement' : 'message');
    _controller.clear();
    if (_announce) {
      setState(() => _announce = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final Message? replyingTo = widget.replyingTo;

    return Material(
      color: ClassChatColors.surface,
      shape: const Border(top: ClassChatShape.hairline),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              if (replyingTo != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: InputChip(
                    key: const Key('composer-cancel-reply'),
                    avatar: const Icon(Icons.reply, size: 16),
                    label: Text('Replying to ${replyingTo.author.name}'),
                    onDeleted: widget.onCancelReply,
                  ),
                ),
              if (!widget.enabled && widget.disabledHint != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 2, 8, 6),
                  child: Text(
                    widget.disabledHint!,
                    key: const Key('composer-disabled-hint'),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: ClassChatColors.mutedText,
                    ),
                  ),
                ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: <Widget>[
                  if (widget.canAnnounce)
                    IconButton(
                      key: const Key('composer-announce'),
                      tooltip: _announce
                          ? 'Sending as an announcement'
                          : 'Send as an announcement',
                      onPressed: widget.enabled
                          ? () => setState(() => _announce = !_announce)
                          : null,
                      isSelected: _announce,
                      icon: Icon(
                        Icons.campaign,
                        color: _announce
                            ? ClassChatColors.announcement
                            : ClassChatColors.mutedText,
                      ),
                    ),
                  Expanded(
                    child: TextField(
                      key: const Key('composer-field'),
                      controller: _controller,
                      enabled: widget.enabled,
                      minLines: 1,
                      maxLines: 5,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _send(),
                      decoration: InputDecoration(
                        hintText: widget.enabled
                            ? (_announce
                                  ? 'Write an announcement…'
                                  : 'Message the class…')
                            : 'Chat is limited to reactions',
                        filled: true,
                        fillColor: scheme.surfaceContainerHighest.withValues(
                          alpha: 0.4,
                        ),
                        border: const OutlineInputBorder(
                          borderRadius: BorderRadius.all(Radius.circular(24)),
                          borderSide: BorderSide.none,
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  IconButton.filled(
                    key: const Key('composer-send'),
                    tooltip: 'Send',
                    onPressed: widget.enabled && !widget.sending ? _send : null,
                    icon: widget.sending
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.send),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
