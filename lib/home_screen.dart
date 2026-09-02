import 'package:flutter/material.dart';
import 'class_model.dart';
import 'chat_screen.dart';

/// The screen shown right after the user logs in.
///
/// Displays all of the classes the user is currently signed up for.
/// Tapping a class opens the group chat for that class.
///
/// NOTE: Classes are hardcoded for the demo. There's a "+" button in the
/// app bar that's wired up to show a placeholder message — this is where
/// "add a class" functionality would go in a future update.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  // Mock data standing in for the user's enrolled classes.
  // Swap this out for real data (from a database/API) later.
  static final List<ClassModel> _myClasses = [
    const ClassModel(
      id: 'cs101',
      name: 'CS 101',
      section: 'Intro to Programming',
      memberCount: 42,
    ),
    const ClassModel(
      id: 'math210',
      name: 'MATH 210',
      section: 'Linear Algebra',
      memberCount: 31,
    ),
    const ClassModel(
      id: 'hist150',
      name: 'HIST 150',
      section: 'World History II',
      memberCount: 58,
    ),
    const ClassModel(
      id: 'phys201',
      name: 'PHYS 201',
      section: 'Physics for Engineers',
      memberCount: 27,
    ),
  ];

  void _onAddClassPressed(BuildContext context) {
    // Placeholder for future functionality: letting users search for
    // and join/add classes themselves. For now, just show a note.
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Adding classes is coming in a future update!'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('My Classes'),
        actions: [
          IconButton(
            icon: const Icon(Icons.add),
            tooltip: 'Add a class',
            onPressed: () => _onAddClassPressed(context),
          ),
        ],
      ),
      body: _myClasses.isEmpty
          ? const Center(child: Text('You have no classes yet.'))
          : ListView.separated(
        padding: const EdgeInsets.symmetric(vertical: 8),
        itemCount: _myClasses.length,
        separatorBuilder: (context, index) => const Divider(height: 1),
        itemBuilder: (context, index) {
          final classItem = _myClasses[index];
          return ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 8,
            ),
            leading: CircleAvatar(
              child: Text(
                classItem.name.isNotEmpty ? classItem.name[0] : '?',
              ),
            ),
            title: Text(
              classItem.name,
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            subtitle: Text(classItem.section),
            trailing: Text('${classItem.memberCount} members'),
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => ChatScreen(classModel: classItem),
                ),
              );
            },
          );
        },
      ),
      // Also offering a FAB as an alternate, more discoverable entry point
      // for adding a class (same placeholder action as the app bar button).
      floatingActionButton: FloatingActionButton(
        onPressed: () => _onAddClassPressed(context),
        tooltip: 'Add a class',
        child: const Icon(Icons.add),
      ),
    );
  }
}