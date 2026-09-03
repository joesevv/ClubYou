/// The author stub embedded in every message. Note this is NOT a [Member]: it
/// has no `joinedAt` and never an email.
class MessageAuthor {
  final String id;
  final String name;
  final String? pictureUrl;

  /// "teacher" | "student".
  final String roleInClass;

  const MessageAuthor({
    required this.id,
    required this.name,
    required this.pictureUrl,
    required this.roleInClass,
  });

  bool get isTeacher => roleInClass == 'teacher';

  factory MessageAuthor.fromJson(Map<String, dynamic> json) => MessageAuthor(
    id: json['id'] as String,
    name: json['name'] as String,
    pictureUrl: json['pictureUrl'] as String?,
    roleInClass: json['roleInClass'] as String,
  );
}

/// A chat message or announcement.
///
/// `replies` is present ONLY on top-level messages (oldest first). Reply
/// objects have no `replies` key at all, which parses to an empty list.
class Message {
  final String id;
  final String classId;
  final String? parentId;

  /// "message" | "announcement".
  final String kind;

  /// "" when the message has been deleted.
  final String body;
  final DateTime createdAt;
  final DateTime? deletedAt;
  final MessageAuthor author;
  final int upvotes;
  final int downvotes;
  final int score;

  /// -1 | 0 | 1.
  final int myVote;
  final List<Message> replies;

  const Message({
    required this.id,
    required this.classId,
    required this.parentId,
    required this.kind,
    required this.body,
    required this.createdAt,
    required this.deletedAt,
    required this.author,
    required this.upvotes,
    required this.downvotes,
    required this.score,
    required this.myVote,
    this.replies = const <Message>[],
  });

  bool get isDeleted => deletedAt != null;
  bool get isAnnouncement => kind == 'announcement';
  bool get isReply => parentId != null;

  factory Message.fromJson(Map<String, dynamic> json) {
    final Object? rawReplies = json['replies'];
    return Message(
      id: json['id'] as String,
      classId: json['classId'] as String,
      parentId: json['parentId'] as String?,
      kind: json['kind'] as String,
      body: json['body'] as String? ?? '',
      createdAt: DateTime.parse(json['createdAt'] as String),
      deletedAt: json['deletedAt'] == null
          ? null
          : DateTime.parse(json['deletedAt'] as String),
      author: MessageAuthor.fromJson(
        (json['author'] as Map).cast<String, dynamic>(),
      ),
      upvotes: (json['upvotes'] as num).toInt(),
      downvotes: (json['downvotes'] as num).toInt(),
      score: (json['score'] as num).toInt(),
      myVote: (json['myVote'] as num).toInt(),
      replies: rawReplies is List
          ? rawReplies
                .map(
                  (Object? e) =>
                      Message.fromJson((e as Map).cast<String, dynamic>()),
                )
                .toList(growable: false)
          : const <Message>[],
    );
  }

  Message copyWith({
    String? body,
    DateTime? deletedAt,
    int? upvotes,
    int? downvotes,
    int? score,
    int? myVote,
    List<Message>? replies,
  }) => Message(
    id: id,
    classId: classId,
    parentId: parentId,
    kind: kind,
    body: body ?? this.body,
    createdAt: createdAt,
    deletedAt: deletedAt ?? this.deletedAt,
    author: author,
    upvotes: upvotes ?? this.upvotes,
    downvotes: downvotes ?? this.downvotes,
    score: score ?? this.score,
    myVote: myVote ?? this.myVote,
    replies: replies ?? this.replies,
  );
}
