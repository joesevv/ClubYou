import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../class_model.dart';
import '../services/class_chat_api.dart';
import '../services/locator.dart';
import '../util/colors.dart';

/// The join code as a QR plus large text. Teachers can rotate it, which
/// invalidates the old one — hence the confirmation.
///
/// Pops with the (possibly rotated) [ClassModel] so the caller can refresh
/// without another round trip.
class ClassQrScreen extends StatefulWidget {
  final ClassModel classRoom;

  const ClassQrScreen({super.key, required this.classRoom});

  @override
  State<ClassQrScreen> createState() => _ClassQrScreenState();
}

class _ClassQrScreenState extends State<ClassQrScreen> {
  late ClassModel _classRoom = widget.classRoom;
  bool _rotating = false;

  Future<void> _copy() async {
    final String? code = _classRoom.joinCode;
    if (code == null) {
      return;
    }
    await Clipboard.setData(ClipboardData(text: code));
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('Join code copied.')));
  }

  Future<void> _rotate() async {
    final bool confirmed =
        await showDialog<bool>(
          context: context,
          builder: (BuildContext dialogContext) => AlertDialog(
            title: const Text('Rotate join code?'),
            content: const Text(
              'The current code stops working immediately. Anyone already in '
              'the class stays in.',
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                key: const Key('qr-rotate-confirm'),
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: const Text('Rotate'),
              ),
            ],
          ),
        ) ??
        false;
    if (!confirmed) {
      return;
    }

    setState(() => _rotating = true);
    try {
      final ClassModel updated = await Services.api.rotateJoinCode(
        _classRoom.id,
      );
      if (!mounted) {
        return;
      }
      setState(() => _classRoom = _classRoom.applyUpdate(updated));
    } on ApiException catch (error) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(error.message)));
    } finally {
      if (mounted) {
        setState(() => _rotating = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final String? code = _classRoom.joinCode;

    return PopScope<Object?>(
      // The rotated code has to travel back to whoever pushed this screen, and
      // the user leaves with the system back gesture as often as the arrow.
      canPop: false,
      onPopInvokedWithResult: (bool didPop, Object? _) {
        if (!didPop) {
          Navigator.of(context).pop(_classRoom);
        }
      },
      child: Scaffold(
        appBar: AppBar(title: Text(_classRoom.name)),
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: code == null
                  ? Text(
                      'Only the class teacher can see the join code.',
                      textAlign: TextAlign.center,
                      style: text.bodyMedium,
                    )
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(
                          'Students join with this code',
                          style: text.titleMedium,
                        ),
                        const SizedBox(height: 16),
                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: ClassChatShape.borderRadius,
                            border: Border.all(color: ClassChatColors.border),
                          ),
                          child: QrImageView(
                            key: const Key('qr-image'),
                            data: code,
                            version: QrVersions.auto,
                            size: 240,
                            backgroundColor: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 24),
                        SelectableText(
                          code,
                          key: const Key('qr-join-code'),
                          style: text.headlineMedium?.copyWith(
                            fontFamily: 'monospace',
                            fontWeight: FontWeight.w700,
                            letterSpacing: 6,
                          ),
                        ),
                        const SizedBox(height: 20),
                        OutlinedButton.icon(
                          key: const Key('qr-copy'),
                          onPressed: _copy,
                          icon: const Icon(Icons.copy),
                          label: const Text('Copy code'),
                        ),
                        if (_classRoom.isTeacher) ...<Widget>[
                          const SizedBox(height: 10),
                          TextButton.icon(
                            key: const Key('qr-rotate'),
                            onPressed: _rotating ? null : _rotate,
                            icon: const Icon(Icons.autorenew),
                            label: Text(
                              _rotating ? 'Rotating…' : 'Rotate code',
                            ),
                          ),
                        ],
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }
}
