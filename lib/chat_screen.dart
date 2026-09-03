import 'dart:async';

import 'package:flutter/material.dart';

import 'models/chat_event.dart';
import 'class_model.dart';
import 'models/member.dart';
import 'models/message.dart';
import 'services/chat_socket.dart';
import 'services/class_chat_api.dart';
import 'services/locator.dart';
import 'util/colors.dart';
import 'widgets/composer.dart';
import 'widgets/members_drawer.dart';
import 'widgets/message_tile.dart';
import 'screens/class_qr_screen.dart';

/// One row of the flattened message list. Replies carry [isReply] so the tile
/// can indent and drop its own "Reply" action.
class _Row {
  final Message message;
  final bool isReply;

  const _Row(this.message, {this.isReply = false});
}

/// Group chat screen for a single class.
///
/// Messages, replies, votes and announcements all come from the ClubYou
/// server: the screen reads them over REST and then subscribes to the shared
/// WebSocket for live `message.created`, `message.deleted`, `vote.updated`,
/// `class.updated` and `member.joined` frames. Scrolling up pages older
/// messages in. The drawer lists the members and, for a teacher, flips the
/// room between "open" and "Reactions only".
///
/// The list is `reverse: true`, so index 0 sits at the BOTTOM. Server order is
/// newest-first, which lines up: message[0]'s group takes the lowest indices.
/// Within a group the replies are emitted newest-index-last so they read
/// parent → oldest reply → newest reply down the screen.
class ChatScreen extends StatefulWidget {
  final ClassModel classModel;

  const ChatScreen({super.key, required this.classModel});

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final ScrollController _scroll = ScrollController();

  late ClassModel _classRoom = widget.classModel;
  List<Message> _messages = <Message>[];
  List<Member> _members = <Member>[];

  StreamSubscription<ChatEvent>? _events;
  Message? _replyingTo;

  bool _loading = true;
  bool _loadingMore = false;
  bool _loadingMembers = true;
  bool _sending = false;
  bool _hasMore = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _loadMessages();
    _loadMembers();
    _openSocket();
  }

  @override
  void dispose() {
    _events?.cancel();
    if (Services.hasSocket) {
      Services.socket.unsubscribe(_classRoom.id);
    }
    _scroll.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------------ loading

  Future<void> _loadMessages() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final MessagePage page = await Services.api.listMessages(_classRoom.id);
      if (!mounted) {
        return;
      }
      setState(() {
        _messages = page.messages;
        _hasMore = page.hasMore;
        _loading = false;
      });
    } on ApiException catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _loading = false;
        _error = error.message;
      });
    }
  }

  Future<void> _loadMembers() async {
    setState(() => _loadingMembers = true);
    try {
      final List<Member> members = await Services.api.listMembers(
        _classRoom.id,
      );
      if (!mounted) {
        return;
      }
      setState(() {
        _members = members;
        _loadingMembers = false;
      });
    } on ApiException {
      if (mounted) {
        setState(() => _loadingMembers = false);
      }
    }
  }

  /// In a reversed list the *top* of the screen is the far end of the scroll
  /// extent, which is where older messages get pulled in.
  void _onScroll() {
    if (!_scroll.hasClients || _loadingMore || !_hasMore || _loading) {
      return;
    }
    final ScrollPosition position = _scroll.position;
    if (position.pixels >= position.maxScrollExtent - 120) {
      _loadOlder();
    }
  }

  Future<void> _loadOlder() async {
    if (_messages.isEmpty || _loadingMore) {
      return;
    }
    setState(() => _loadingMore = true);
    try {
      final DateTime oldest = _messages.last.createdAt;
      final MessagePage page = await Services.api.listMessages(
        _classRoom.id,
        before: oldest,
      );
      if (!mounted) {
        return;
      }
      final Set<String> known = _messages.map((Message m) => m.id).toSet();
      setState(() {
        _messages = <Message>[
          ..._messages,
          ...page.messages.where((Message m) => !known.contains(m.id)),
        ];
        _hasMore = page.hasMore;
        _loadingMore = false;
      });
    } on ApiException {
      if (mounted) {
        setState(() => _loadingMore = false);
      }
    }
  }

  // ------------------------------------------------------------------- socket

  Future<void> _openSocket() async {
    final String? token = Services.session?.token;
    if (token == null) {
      return;
    }
    final ChatSocket socket = Services.socket;
    _events = socket.events.listen(_onEvent);
    await socket.connect(token);
    socket.subscribe(_classRoom.id);
  }

  void _onEvent(ChatEvent event) {
    switch (event) {
      case MessageCreatedEvent(:final String classId, :final Message message):
        if (classId == _classRoom.id) {
          setState(() => _insert(message));
        }
      case MessageDeletedEvent(
        :final String classId,
        :final String messageId,
      ):
        if (classId == _classRoom.id) {
          setState(
            () => _mutate(
              messageId,
              (Message m) => m.copyWith(
                body: '',
                deletedAt: m.deletedAt ?? DateTime.now().toUtc(),
              ),
            ),
          );
        }
      case VoteUpdatedEvent(
        :final String classId,
        :final String messageId,
        :final int upvotes,
        :final int downvotes,
        :final int score,
      ):
        if (classId == _classRoom.id) {
          // myVote is per-user and never arrives on the broadcast, so keep it.
          setState(
            () => _mutate(
              messageId,
              (Message m) => m.copyWith(
                upvotes: upvotes,
                downvotes: downvotes,
                score: score,
              ),
            ),
          );
        }
      case ClassUpdatedEvent(:final String classId, :final ClassModel classRoom):
        if (classId == _classRoom.id) {
          setState(() => _classRoom = _classRoom.applyUpdate(classRoom));
        }
      case MemberJoinedEvent(:final String classId):
        if (classId == _classRoom.id) {
          _loadMembers();
        }
      case ReadyEvent():
      case SubscribedEvent():
        break;
      case ChatErrorEvent(:final String message):
        _showMessage(message);
    }
  }

  // -------------------------------------------------------------- list edits

  /// Adds [message] unless its id is already on screen — the POST response and
  /// the broadcast carry the same message.
  void _insert(Message message) {
    if (_contains(message.id)) {
      return;
    }
    final String? parentId = message.parentId;
    if (parentId == null) {
      _messages = <Message>[message, ..._messages];
      return;
    }
    _messages = _messages
        .map(
          (Message m) => m.id == parentId
              ? m.copyWith(replies: <Message>[...m.replies, message])
              : m,
        )
        .toList();
  }

  bool _contains(String id) => _messages.any(
    (Message m) => m.id == id || m.replies.any((Message r) => r.id == id),
  );

  /// Applies [change] to whichever message (top-level or reply) has [id].
  void _mutate(String id, Message Function(Message) change) {
    _messages = _messages.map((Message m) {
      if (m.id == id) {
        return change(m).copyWith(replies: m.replies);
      }
      if (m.replies.any((Message r) => r.id == id)) {
        return m.copyWith(
          replies: m.replies
              .map((Message r) => r.id == id ? change(r) : r)
              .toList(),
        );
      }
      return m;
    }).toList();
  }

  Message? _find(String id) {
    for (final Message m in _messages) {
      if (m.id == id) {
        return m;
      }
      for (final Message r in m.replies) {
        if (r.id == id) {
          return r;
        }
      }
    }
    return null;
  }

  // ----------------------------------------------------------------- actions

  Future<void> _vote(Message message, int value) async {
    final Message? before = _find(message.id);
    if (before == null) {
      return;
    }
    // Optimistic: move the arrows now, reconcile with the PUT response.
    int up = before.upvotes;
    int down = before.downvotes;
    if (before.myVote == 1) {
      up--;
    } else if (before.myVote == -1) {
      down--;
    }
    if (value == 1) {
      up++;
    } else if (value == -1) {
      down++;
    }
    setState(
      () => _mutate(
        message.id,
        (Message m) => m.copyWith(
          upvotes: up,
          downvotes: down,
          score: up - down,
          myVote: value,
        ),
      ),
    );

    try {
      final VoteResult result = await Services.api.vote(message.id, value);
      if (!mounted) {
        return;
      }
      setState(
        () => _mutate(
          message.id,
          (Message m) => m.copyWith(
            upvotes: result.upvotes,
            downvotes: result.downvotes,
            score: result.score,
            myVote: result.myVote,
          ),
        ),
      );
    } on ApiException catch (error) {
      if (!mounted) {
        return;
      }
      setState(
        () => _mutate(
          message.id,
          (Message m) => m.copyWith(
            upvotes: before.upvotes,
            downvotes: before.downvotes,
            score: before.score,
            myVote: before.myVote,
          ),
        ),
      );
      _showMessage(error.message);
    }
  }

  Future<void> _send(String body, String kind) async {
    final Message? parent = _replyingTo;
    setState(() => _sending = true);
    try {
      final Message created = await Services.api.postMessage(
        _classRoom.id,
        body: body,
        parentId: parent?.id,
        kind: kind,
      );
      if (!mounted) {
        return;
      }
      setState(() {
        _insert(created);
        _replyingTo = null;
        _sending = false;
      });
    } on ApiException catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _sending = false);
      _showMessage(
        error.code == 'CHAT_REACT_ONLY'
            ? 'The teacher has limited this class to reactions.'
            : error.message,
      );
    }
  }

  Future<void> _confirmDelete(Message message) async {
    final bool confirmed =
        await showDialog<bool>(
          context: context,
          builder: (BuildContext dialogContext) => AlertDialog(
            title: const Text('Delete message?'),
            content: const Text('It stays in the thread marked as deleted.'),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                key: const Key('delete-confirm'),
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: const Text('Delete'),
              ),
            ],
          ),
        ) ??
        false;
    if (!confirmed) {
      return;
    }
    try {
      await Services.api.deleteMessage(message.id);
      if (!mounted) {
        return;
      }
      setState(
        () => _mutate(
          message.id,
          (Message m) =>
              m.copyWith(body: '', deletedAt: DateTime.now().toUtc()),
        ),
      );
    } on ApiException catch (error) {
      _showMessage(error.message);
    }
  }

  Future<void> _setReactOnly(bool value) async {
    final ClassModel previous = _classRoom;
    setState(
      () => _classRoom = _classRoom.copyWith(
        chatMode: value ? 'react_only' : 'open',
      ),
    );
    try {
      final ClassModel updated = await Services.api.updateClass(
        _classRoom.id,
        chatMode: value ? 'react_only' : 'open',
      );
      if (!mounted) {
        return;
      }
      setState(() => _classRoom = _classRoom.applyUpdate(updated));
    } on ApiException catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _classRoom = previous);
      _showMessage(error.message);
    }
  }

  Future<void> _openQr() async {
    final ClassModel? updated = await Navigator.of(context).push<ClassModel>(
      MaterialPageRoute<ClassModel>(
        builder: (BuildContext context) => ClassQrScreen(classRoom: _classRoom),
      ),
    );
    if (updated != null && mounted) {
      setState(() => _classRoom = _classRoom.applyUpdate(updated));
    }
  }

  void _showMessage(String message) {
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  // -------------------------------------------------------------------- view

  List<_Row> get _rows {
    final List<_Row> rows = <_Row>[];
    for (final Message message in _messages) {
      for (final Message reply in message.replies.reversed) {
        rows.add(_Row(reply, isReply: true));
      }
      rows.add(_Row(message));
    }
    return rows;
  }

  bool get _amTeacherHere => _classRoom.isTeacher;

  bool get _canCompose => !_classRoom.isReactOnly || _amTeacherHere;

  bool _canDelete(Message message) =>
      _amTeacherHere || message.author.id == Services.session?.user.id;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final String section = _classRoom.section;

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(_classRoom.name),
            if (section.isNotEmpty)
              Text(
                section,
                style: text.bodySmall?.copyWith(
                  color: ClassChatColors.mutedText,
                ),
              ),
          ],
        ),
        actions: <Widget>[
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Center(child: _ModeChip(reactOnly: _classRoom.isReactOnly)),
          ),
        ],
      ),
      drawer: MembersDrawer(
        classRoom: _classRoom,
        members: _members,
        loading: _loadingMembers,
        onReactOnlyChanged: _amTeacherHere ? _setReactOnly : null,
        onShowJoinCode: _amTeacherHere
            ? () {
                Navigator.of(context).pop();
                _openQr();
              }
            : null,
      ),
      body: Column(
        children: <Widget>[
          if (_classRoom.isReactOnly && !_amTeacherHere)
            const _ReactOnlyBanner(),
          Expanded(child: _list()),
          Composer(
            enabled: _canCompose,
            canAnnounce: _amTeacherHere,
            replyingTo: _replyingTo,
            sending: _sending,
            disabledHint: _canCompose
                ? null
                : 'Only upvotes and downvotes are open right now.',
            onCancelReply: () => setState(() => _replyingTo = null),
            onSend: _send,
          ),
        ],
      ),
    );
  }

  Widget _list() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    final String? error = _error;
    if (error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(error, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: _loadMessages,
                child: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }
    if (_messages.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(
            _canCompose
                ? 'No messages yet. Say something.'
                : 'No messages yet.',
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(color: ClassChatColors.mutedText),
          ),
        ),
      );
    }

    final List<_Row> rows = _rows;
    return ListView.builder(
      key: const Key('chat-list'),
      controller: _scroll,
      reverse: true,
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: rows.length + (_loadingMore ? 1 : 0),
      itemBuilder: (BuildContext context, int index) {
        if (index >= rows.length) {
          return const Padding(
            padding: EdgeInsets.all(12),
            child: Center(
              child: SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          );
        }
        final _Row row = rows[index];
        return MessageTile(
          message: row.message,
          isReply: row.isReply,
          canDelete: _canDelete(row.message),
          onVote: (int value) => _vote(row.message, value),
          onReply: row.isReply || !_canCompose
              ? null
              : () => setState(() => _replyingTo = row.message),
          onDelete: () => _confirmDelete(row.message),
        );
      },
    );
  }
}

class _ModeChip extends StatelessWidget {
  final bool reactOnly;

  const _ModeChip({required this.reactOnly});

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final Color background = reactOnly
        ? scheme.tertiaryContainer
        : scheme.surfaceContainerHighest;
    final Color foreground = reactOnly
        ? scheme.onTertiaryContainer
        : ClassChatColors.mutedText;
    return Container(
      key: const Key('chat-mode-chip'),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        reactOnly ? 'Reactions only' : 'Open chat',
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: foreground,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _ReactOnlyBanner extends StatelessWidget {
  const _ReactOnlyBanner();

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Container(
      key: const Key('react-only-banner'),
      width: double.infinity,
      color: scheme.tertiaryContainer,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: <Widget>[
          Icon(
            Icons.thumbs_up_down_outlined,
            size: 18,
            color: scheme.onTertiaryContainer,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Reactions only — the teacher has limited chat to upvotes/'
              'downvotes',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: scheme.onTertiaryContainer,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
