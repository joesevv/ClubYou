/// Represents a single class the user is enrolled in.
///
/// For the demo, we're using hardcoded/mock data (see HomeScreen).
/// In a future update, this could be populated from a database or API
/// once "add class" functionality is built out.
class ClassModel {
  final String id;
  final String name; // e.g. "CS 101"
  final String section; // e.g. "Section 002" or instructor name
  final int memberCount;

  const ClassModel({
    required this.id,
    required this.name,
    required this.section,
    required this.memberCount,
  });
}