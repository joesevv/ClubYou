/// A ClassChat account. `role` is the account-level role: only teachers may
/// create classes.
class User {
  final String id;
  final String email;
  final String name;
  final String? pictureUrl;

  /// "teacher" | "student".
  final String role;

  const User({
    required this.id,
    required this.email,
    required this.name,
    required this.pictureUrl,
    required this.role,
  });

  bool get isTeacher => role == 'teacher';

  factory User.fromJson(Map<String, dynamic> json) => User(
    id: json['id'] as String,
    email: json['email'] as String,
    name: json['name'] as String,
    pictureUrl: json['pictureUrl'] as String?,
    role: json['role'] as String,
  );

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'email': email,
    'name': name,
    'pictureUrl': pictureUrl,
    'role': role,
  };
}
