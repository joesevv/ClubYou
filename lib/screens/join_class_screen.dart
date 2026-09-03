import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../class_model.dart';
import '../services/class_chat_api.dart';
import '../services/locator.dart';
import '../util/colors.dart';
import '../util/join_code.dart';

/// Type the 8-character code the teacher hands out. Pops with the joined
/// [ClassModel].
class JoinClassScreen extends StatefulWidget {
  const JoinClassScreen({super.key});

  @override
  State<JoinClassScreen> createState() => _JoinClassScreenState();
}

class _JoinClassScreenState extends State<JoinClassScreen> {
  final TextEditingController _code = TextEditingController();

  bool _joining = false;
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _join(String raw) async {
    final String? code = parseJoinCode(raw);
    if (code == null) {
      setState(() => _error = 'That is not a valid 8-character join code.');
      return;
    }
    setState(() {
      _joining = true;
      _error = null;
    });
    try {
      final ClassModel joined = await Services.api.joinClass(code);
      if (!mounted) {
        return;
      }
      Navigator.of(context).pop(joined);
    } on ApiException catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _joining = false;
        _error = switch (error.code) {
          'INVALID_JOIN_CODE' => 'No class has that code. Check it and retry.',
          'ALREADY_MEMBER' => 'You are already in that class.',
          _ => error.message,
        };
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Join class')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                'Ask your teacher for the 8-character class code, or read it '
                'off their QR code with any camera app.',
                style: text.bodyMedium?.copyWith(
                  color: ClassChatColors.mutedText,
                ),
              ),
              const SizedBox(height: 24),
              TextField(
                key: const Key('join-code-field'),
                controller: _code,
                textCapitalization: TextCapitalization.characters,
                maxLength: 8,
                textAlign: TextAlign.center,
                style: text.headlineSmall?.copyWith(
                  fontFamily: 'monospace',
                  letterSpacing: 6,
                ),
                inputFormatters: <TextInputFormatter>[
                  FilteringTextInputFormatter.allow(RegExp('[A-Za-z0-9]')),
                  _UpperCaseFormatter(),
                ],
                decoration: const InputDecoration(
                  counterText: '',
                  hintText: 'ABCD1234',
                ),
                onSubmitted: _joining ? null : _join,
              ),
              if (_error != null) ...<Widget>[
                const SizedBox(height: 8),
                Text(
                  _error!,
                  key: const Key('join-error'),
                  style: text.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
              ],
              const SizedBox(height: 12),
              FilledButton(
                key: const Key('join-submit'),
                onPressed: _joining ? null : () => _join(_code.text),
                child: Text(_joining ? 'Joining…' : 'Join'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Join codes are stored and sent uppercase.
class _UpperCaseFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) => newValue.copyWith(text: newValue.text.toUpperCase());
}
