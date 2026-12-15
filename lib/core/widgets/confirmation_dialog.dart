import 'package:material_ui/material_ui.dart';
import 'app_form_dialog.dart';
import 'app_inputs.dart';

Future<bool> showConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = 'Confirm',
  bool isDestructive = false,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(message, style: Theme.of(ctx).textTheme.bodyMedium),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return result == true;
}

Future<String?> showStatusNoteDialog(
  BuildContext context, {
  required String statusLabel,
  String initialNote = '',
}) {
  return showDialog<String>(
    context: context,
    builder: (_) => _StatusNoteDialog(
      statusLabel: statusLabel,
      initialNote: initialNote,
    ),
  );
}

class _StatusNoteDialog extends StatefulWidget {
  const _StatusNoteDialog({
    required this.statusLabel,
    required this.initialNote,
  });

  final String statusLabel;
  final String initialNote;

  @override
  State<_StatusNoteDialog> createState() => _StatusNoteDialogState();
}

class _StatusNoteDialogState extends State<_StatusNoteDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialNote);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AppFormDialog(
      title: 'Update Status: ${widget.statusLabel}',
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _controller.text.trim()),
          child: const Text('Update Status'),
        ),
      ],
      children: [
        AppTextField(
          controller: _controller,
          label: 'Optional note',
          hint: 'e.g. Client asked to follow up tomorrow.',
          maxLines: 3,
        ),
      ],
    );
  }
}
