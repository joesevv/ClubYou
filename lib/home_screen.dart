import 'package:flutter/material.dart';
import 'class_model.dart';
import 'chat_screen.dart';
import 'models/user.dart';
import 'screens/class_qr_screen.dart';
import 'screens/create_class_screen.dart';
import 'screens/join_class_screen.dart';
import 'screens/sign_in_screen.dart';
import 'services/class_chat_api.dart';
import 'services/locator.dart';
import 'util/colors.dart';
import 'widgets/avatar.dart';

/// The screen shown right after the user logs in.
///
/// Displays all of the classes the user is currently signed up for.
/// Tapping a class opens the group chat for that class.
///
/// The list comes from the server (`GET /classes`). The "+" button in the app
/// bar and the FAB both open the same thing: teachers get a menu offering
/// "Create class" or "Join class", students go straight to joining.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<ClassModel> _myClasses = <ClassModel>[];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final List<ClassModel> classes = await Services.api.listClasses();
      if (!mounted) {
        return;
      }
      setState(() {
        _myClasses = classes;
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

  /// The app bar "+" and the FAB share this.
  void _onAddClassPressed(BuildContext context) {
    final bool isTeacher = Services.session?.user.role == 'teacher';
    if (!isTeacher) {
      _joinClass();
      return;
    }
    showModalBottomSheet<void>(
      context: context,
      builder: (BuildContext sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            ListTile(
              key: const Key('menu-create-class'),
              leading: const Icon(Icons.add_box_outlined),
              title: const Text('Create class'),
              onTap: () {
                Navigator.of(sheetContext).pop();
                _createClass();
              },
            ),
            ListTile(
              key: const Key('menu-join-class'),
              leading: const Icon(Icons.group_add),
              title: const Text('Join class'),
              onTap: () {
                Navigator.of(sheetContext).pop();
                _joinClass();
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _createClass() async {
    final ClassModel? created = await Navigator.of(context).push<ClassModel>(
      MaterialPageRoute<ClassModel>(
        builder: (BuildContext context) => const CreateClassScreen(),
      ),
    );
    if (created != null && mounted) {
      await _load();
    }
  }

  Future<void> _joinClass() async {
    final ClassModel? joined = await Navigator.of(context).push<ClassModel>(
      MaterialPageRoute<ClassModel>(
        builder: (BuildContext context) => const JoinClassScreen(),
      ),
    );
    if (joined == null || !mounted) {
      return;
    }
    await _load();
    if (!mounted) {
      return;
    }
    await _openChat(joined);
  }

  Future<void> _openChat(ClassModel classItem) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => ChatScreen(classModel: classItem),
      ),
    );
    if (mounted) {
      await _load();
    }
  }

  Future<void> _openQr(ClassModel classItem) async {
    final ClassModel? updated = await Navigator.of(context).push<ClassModel>(
      MaterialPageRoute<ClassModel>(
        builder: (BuildContext context) => ClassQrScreen(classRoom: classItem),
      ),
    );
    if (updated != null && mounted) {
      setState(() {
        final int index = _myClasses.indexWhere(
          (ClassModel c) => c.id == updated.id,
        );
        if (index >= 0) {
          _myClasses[index] = updated;
        }
      });
    }
  }

  Future<void> _signOut() async {
    try {
      await Services.api.logout();
    } on ApiException {
      // The local session goes away either way.
    }
    await Services.auth.signOut();
    await Services.clearSession();
    if (!mounted) {
      return;
    }
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => const SignInScreen(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final User? me = Services.session?.user;

    return Scaffold(
      appBar: AppBar(
        title: const Text('My Classes'),
        actions: [
          IconButton(
            key: const Key('home-add'),
            icon: const Icon(Icons.add),
            tooltip: 'Add a class',
            onPressed: () => _onAddClassPressed(context),
          ),
          if (me != null)
            PopupMenuButton<String>(
              key: const Key('account-menu'),
              tooltip: 'Account',
              onSelected: (String value) {
                if (value == 'signout') {
                  _signOut();
                }
              },
              itemBuilder: (BuildContext context) => <PopupMenuEntry<String>>[
                PopupMenuItem<String>(
                  enabled: false,
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Avatar(
                      name: me.name,
                      pictureUrl: me.pictureUrl,
                      radius: 16,
                    ),
                    title: Text(me.name),
                    subtitle: Text(me.email),
                  ),
                ),
                const PopupMenuDivider(),
                const PopupMenuItem<String>(
                  key: Key('menu-sign-out'),
                  value: 'signout',
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.logout),
                    title: Text('Sign out'),
                  ),
                ),
              ],
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Avatar(
                  name: me.name,
                  pictureUrl: me.pictureUrl,
                  radius: 16,
                ),
              ),
            ),
        ],
      ),
      body: RefreshIndicator(onRefresh: _load, child: _body()),
      // Also offering a FAB as an alternate, more discoverable entry point
      // for adding a class (same action as the app bar button).
      floatingActionButton: FloatingActionButton(
        key: const Key('home-fab'),
        onPressed: () => _onAddClassPressed(context),
        tooltip: 'Add a class',
        child: const Icon(Icons.add),
      ),
    );
  }

  Widget _body() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    final String? error = _error;
    if (error != null) {
      return ListView(
        key: const Key('home-error'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(24),
        children: <Widget>[
          Text(error, textAlign: TextAlign.center),
          const SizedBox(height: 12),
          Center(
            child: FilledButton(
              key: const Key('home-retry'),
              onPressed: _load,
              child: const Text('Retry'),
            ),
          ),
        ],
      );
    }

    if (_myClasses.isEmpty) {
      final bool isTeacher = Services.session?.user.role == 'teacher';
      return ListView(
        key: const Key('home-empty'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(32, 96, 32, 32),
        children: <Widget>[
          const Icon(
            Icons.school_outlined,
            size: 56,
            color: ClassChatColors.mutedText,
          ),
          const SizedBox(height: 16),
          Text(
            isTeacher
                ? 'No classes yet — tap + to create one'
                : 'No classes yet — join one with a code or QR',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ],
      );
    }

    return ListView.separated(
      key: const Key('home-list'),
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: _myClasses.length,
      separatorBuilder: (context, index) => const Divider(height: 1),
      itemBuilder: (context, index) {
        final classItem = _myClasses[index];
        final Color background = classColor(classItem.color);
        return ListTile(
          key: ValueKey<String>('class-tile-${classItem.id}'),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 8,
          ),
          leading: CircleAvatar(
            backgroundColor: background,
            child: Text(
              classItem.initials,
              style: TextStyle(
                color: onClassColor(background),
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          title: Text(
            classItem.name,
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          subtitle: Text(_subtitleFor(classItem)),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (classItem.isReactOnly)
                const Chip(
                  label: Text('Reactions only'),
                  visualDensity: VisualDensity.compact,
                ),
              if (classItem.myRole == 'teacher')
                IconButton(
                  key: ValueKey<String>('class-qr-${classItem.id}'),
                  icon: const Icon(Icons.qr_code_2),
                  tooltip: 'Join code and QR',
                  onPressed: () => _openQr(classItem),
                ),
            ],
          ),
          onTap: () => _openChat(classItem),
        );
      },
    );
  }

  /// "Intro to Programming · 42 members", or just the count when the class has
  /// no section.
  String _subtitleFor(ClassModel classItem) => classItem.section.isEmpty
      ? classItem.memberLabel
      : '${classItem.section} · ${classItem.memberLabel}';
}
