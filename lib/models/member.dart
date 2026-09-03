/// Someone enrolled in a class. `email` is present ONLY when the requester is a
/// teacher of that class, and the `member.joined` WebSocket frame never carries
/// it — so it is nullable.
class Member {
  final String id;
  final String name;
  final String? pictureUrl;

  /// "teacher" | "student".
  final String roleInClass;
  final DateTime joinedAt;
  final String? email;

  const Member({
    required this.id,
    required this.name,
    required this.pictureUrl,
    required this.roleInClass,
    required this.joinedAt,
    required this.email,
  });

  bool get isTeacher => roleInClass == 'teacher';

  factory Member.fromJson(Map<String, dynamic> json) => Member(
    id: json['id'] as String,
    name: json['name'] as String,
    pictureUrl: json['pictureUrl'] as String?,
    roleInClass: json['roleInClass'] as String,
    joinedAt: DateTime.parse(json['joinedAt'] as String),
    email: json['email'] as String?,
  );
}
