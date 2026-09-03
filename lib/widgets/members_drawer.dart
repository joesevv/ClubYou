import 'package:flutter/material.dart';

import '../class_model.dart';
import '../models/member.dart';
import '../util/colors.dart';
import 'avatar.dart';

/// The chat screen's left drawer: who is in the class, plus (for teachers) the
/// class settings that the contract exposes — chat mode and the join code.
class MembersDrawer extends StatelessWidget {
  final ClassModel classRoom;
  final List<Member> members;
  final bool loading;

  /// Teacher-only. Toggling calls PATCH /classes/:id with the new chatMode.
  final ValueChanged<bool>? onReactOnlyChanged;
  final VoidCallback? onShowJoinCode;

  const MembersDrawer({
    super.key,
    required this.classRoom,
    required this.members,
    required this.loading,
    this.onReactOnlyChanged,
    this.onShowJoinCode,
  });

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final Color band = classColor(classRoom.color);
    final Color onBand = onClassColor(band);
    final List<Member> teachers = members
        .where((Member m) => m.isTeacher)
        .toList();
    final List<Member> students = members
        .where((Member m) => !m.isTeacher)
        .toList();
    final String section = classRoom.section;

    return Drawer(
      key: const Key('members-drawer'),
      child: SafeArea(
        child: ListView(
          padding: EdgeInsets.zero,
          children: <Widget>[
            Container(
              width: double.infinity,
              color: band,
              padding: const EdgeInsets.fromLTRB(16, 24, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    classRoom.name,
                    style: text.titleLarge?.copyWith(
                      color: onBand,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (section.isNotEmpty)
                    Text(
                      section,
                      style: text.bodyMedium?.copyWith(
                        color: onBand.withValues(alpha: 0.85),
                      ),
                    ),
                  const SizedBox(height: 6),
                  Text(
                    classRoom.memberLabel,
                    style: text.bodySmall?.copyWith(
                      color: onBand.withValues(alpha: 0.85),
                    ),
                  ),
                ],
              ),
            ),
            if (loading) const LinearProgressIndicator(minHeight: 2),
            if (teachers.isNotEmpty) _SectionHeader(title: 'Teachers'),
            for (final Member member in teachers) _MemberTile(member: member),
            if (students.isNotEmpty) _SectionHeader(title: 'Students'),
            for (final Member member in students) _MemberTile(member: member),
            if (!loading && members.isEmpty)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text('No members loaded yet.'),
              ),
            if (classRoom.isTeacher) ...<Widget>[
              const Divider(height: 24),
              _SectionHeader(title: 'Class settings'),
              SwitchListTile(
                key: const Key('react-only-switch'),
                value: classRoom.isReactOnly,
                onChanged: onReactOnlyChanged,
                title: const Text('Reactions only'),
                subtitle: const Text('Students can only vote'),
                secondary: const Icon(Icons.thumbs_up_down_outlined),
              ),
              ListTile(
                key: const Key('drawer-show-qr'),
                leading: const Icon(Icons.qr_code_2),
                title: const Text('Show QR / join code'),
                onTap: onShowJoinCode,
              ),
            ],
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String title;

  const _SectionHeader({required this.title});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
    child: Text(
      title,
      style: Theme.of(context).textTheme.labelLarge?.copyWith(
        color: ClassChatColors.mutedText,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.4,
      ),
    ),
  );
}

class _MemberTile extends StatelessWidget {
  final Member member;

  const _MemberTile({required this.member});

  @override
  Widget build(BuildContext context) {
    final String? email = member.email;
    return ListTile(
      key: ValueKey<String>('member-${member.id}'),
      dense: true,
      leading: Avatar(
        name: member.name,
        pictureUrl: member.pictureUrl,
        radius: 16,
      ),
      title: Row(
        children: <Widget>[
          Flexible(
            child: Text(member.name, overflow: TextOverflow.ellipsis),
          ),
          if (member.isTeacher) ...<Widget>[
            const SizedBox(width: 6),
            const TeacherBadge(),
          ],
        ],
      ),
      subtitle: email == null
          ? null
          : Text(email, overflow: TextOverflow.ellipsis),
    );
  }
}
