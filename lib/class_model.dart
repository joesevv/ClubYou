/// Represents a single class the user is enrolled in.
///
/// For the demo, we're using hardcoded/mock data (see HomeScreen).
/// In a future update, this could be populated from a database or API
/// once "add class" functionality is built out.
///
/// The server now fills this in (`GET /classes`). Two fields are conditional in
/// that contract:
///  * `joinCode` is present ONLY when `myRole == "teacher"`.
///  * the WebSocket `class.updated` frame sends a class with NO `joinCode` and
///    NO `myRole`, so both are nullable and [applyUpdate] keeps the local
///    values when the incoming copy omits them.
class ClassModel {
  final String id;
  final String name; // e.g. "CS 101"
  final String section; // e.g. "Section 002" or instructor name
  final int memberCount;

  /// Free-text blurb, absent on most classes.
  final String? description;

  /// "#RRGGBB".
  final String color;
  final String ownerId;
  final String ownerName;

  /// "open" | "react_only".
  final String chatMode;

  /// "teacher" | "student", or null on a `class.updated` payload.
  final String? myRole;

  /// Present only when [myRole] is "teacher".
  final String? joinCode;
  final DateTime? createdAt;

  const ClassModel({
    required this.id,
    required this.name,
    required this.section,
    required this.memberCount,
    this.description,
    this.color = '#673AB7',
    this.ownerId = '',
    this.ownerName = '',
    this.chatMode = 'open',
    this.myRole,
    this.joinCode,
    this.createdAt,
  });

  bool get isTeacher => myRole == 'teacher';
  bool get isReactOnly => chatMode == 'react_only';

  /// Initials for the tile avatar, e.g. "Algebra II" -> "AI".
  String get initials {
    final List<String> words = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((String w) => w.isNotEmpty)
        .toList();
    if (words.isEmpty) {
      return '?';
    }
    if (words.length == 1) {
      final String w = words.first;
      return (w.length == 1 ? w : w.substring(0, 2)).toUpperCase();
    }
    return (words[0][0] + words[1][0]).toUpperCase();
  }

  /// "1 member" / "24 members".
  String get memberLabel => memberCount == 1 ? '1 member' : '$memberCount members';

  /// A null `section` in the payload becomes '' so the field stays non-nullable.
  factory ClassModel.fromJson(Map<String, dynamic> json) => ClassModel(
    id: json['id'] as String,
    name: json['name'] as String,
    section: json['section'] as String? ?? '',
    memberCount: (json['memberCount'] as num).toInt(),
    description: json['description'] as String?,
    color: json['color'] as String? ?? '#673AB7',
    ownerId: json['ownerId'] as String? ?? '',
    ownerName: json['ownerName'] as String? ?? '',
    chatMode: json['chatMode'] as String? ?? 'open',
    myRole: json['myRole'] as String?,
    joinCode: json['joinCode'] as String?,
    createdAt: json['createdAt'] == null
        ? null
        : DateTime.parse(json['createdAt'] as String),
  );

  ClassModel copyWith({
    String? name,
    String? section,
    String? description,
    String? color,
    String? ownerName,
    String? chatMode,
    int? memberCount,
    String? myRole,
    String? joinCode,
  }) => ClassModel(
    id: id,
    name: name ?? this.name,
    section: section ?? this.section,
    memberCount: memberCount ?? this.memberCount,
    description: description ?? this.description,
    color: color ?? this.color,
    ownerId: ownerId,
    ownerName: ownerName ?? this.ownerName,
    chatMode: chatMode ?? this.chatMode,
    myRole: myRole ?? this.myRole,
    joinCode: joinCode ?? this.joinCode,
    createdAt: createdAt,
  );

  /// Folds a (possibly partial) server payload — typically the `class.updated`
  /// WebSocket frame — over this instance, keeping `myRole`/`joinCode` when the
  /// incoming copy leaves them out.
  ClassModel applyUpdate(ClassModel incoming) => copyWith(
    name: incoming.name,
    section: incoming.section,
    description: incoming.description,
    color: incoming.color,
    ownerName: incoming.ownerName,
    chatMode: incoming.chatMode,
    memberCount: incoming.memberCount,
    myRole: incoming.myRole,
    joinCode: incoming.joinCode,
  );
}
