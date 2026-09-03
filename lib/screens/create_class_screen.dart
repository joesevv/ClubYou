import 'package:flutter/material.dart';

import '../config/app_config.dart';
import '../class_model.dart';
import '../services/class_chat_api.dart';
import '../services/locator.dart';
import '../util/colors.dart';
import 'class_qr_screen.dart';

/// Teacher-only. On success the join code is shown straight away, then this
/// screen pops with the created class.
class CreateClassScreen extends StatefulWidget {
  const CreateClassScreen({super.key});

  @override
  State<CreateClassScreen> createState() => _CreateClassScreenState();
}

class _CreateClassScreenState extends State<CreateClassScreen> {
  final TextEditingController _name = TextEditingController();
  final TextEditingController _section = TextEditingController();
  final TextEditingController _description = TextEditingController();

  String _color = kClassPalette.first;
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    _section.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    final String name = _name.text.trim();
    if (name.isEmpty) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('A class needs a name.')));
      return;
    }
    setState(() => _saving = true);
    try {
      final ClassModel created = await Services.api.createClass(
        name: name,
        section: _section.text.trim(),
        description: _description.text.trim(),
        color: _color,
      );
      if (!mounted) {
        return;
      }
      await Navigator.of(context).push<ClassModel>(
        MaterialPageRoute<ClassModel>(
          builder: (BuildContext context) => ClassQrScreen(classRoom: created),
        ),
      );
      if (!mounted) {
        return;
      }
      Navigator.of(context).pop(created);
    } on ApiException catch (error) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(error.message)));
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Create class')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: <Widget>[
            TextField(
              key: const Key('create-name'),
              controller: _name,
              autofocus: true,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Class name',
                hintText: 'Algebra II',
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              key: const Key('create-section'),
              controller: _section,
              decoration: const InputDecoration(
                labelText: 'Section (optional)',
                hintText: 'Period 3',
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              key: const Key('create-description'),
              controller: _description,
              minLines: 2,
              maxLines: 4,
              decoration: const InputDecoration(
                labelText: 'Description (optional)',
              ),
            ),
            const SizedBox(height: 22),
            Text('Colour', style: text.titleSmall),
            const SizedBox(height: 8),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: <Widget>[
                for (final String hex in kClassPalette)
                  _ColorChip(
                    key: Key('create-color-$hex'),
                    hex: hex,
                    selected: _color == hex,
                    onTap: () => setState(() => _color = hex),
                  ),
              ],
            ),
            const SizedBox(height: 28),
            FilledButton(
              key: const Key('create-submit'),
              onPressed: _saving ? null : _create,
              child: Text(_saving ? 'Creating…' : 'Create class'),
            ),
          ],
        ),
      ),
    );
  }
}

class _ColorChip extends StatelessWidget {
  final String hex;
  final bool selected;
  final VoidCallback onTap;

  const _ColorChip({
    super.key,
    required this.hex,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final Color color = classColor(hex);
    return InkWell(
      onTap: onTap,
      customBorder: const CircleBorder(),
      child: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: Border.all(
            color: selected
                ? Theme.of(context).colorScheme.onSurface
                : Colors.transparent,
            width: 2,
          ),
        ),
        child: selected
            ? Icon(Icons.check, size: 20, color: onClassColor(color))
            : null,
      ),
    );
  }
}
