import 'package:material_ui/material_ui.dart';

import '../api/api_exception.dart';
import '../error_messages.dart';
import 'form_widgets.dart';

// Dialogs open inside the nearest navigator, so that they disappear together
// with the owner area when the session ends.

Future<bool> confirmDiscard(BuildContext context) async =>
    await showDialog<bool>(
      context: context,
      useRootNavigator: false,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const Text('Discard your changes?'),
        content: const Text('What you typed has not been saved.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep editing'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Discard'),
          ),
        ],
      ),
    ) ??
    false;

/// Asks first, then runs [remove] while the dialog stays open, so an error is
/// shown where the user is looking. Returns whether it was removed.
Future<bool> confirmRemove(
  BuildContext context, {
  required String title,
  required String message,
  required Future<void> Function() remove,
}) async =>
    await showDialog<bool>(
      context: context,
      useRootNavigator: false,
      builder: (_) =>
          _RemoveDialog(title: title, message: message, remove: remove),
    ) ??
    false;

class _RemoveDialog extends StatefulWidget {
  const _RemoveDialog({
    required this.title,
    required this.message,
    required this.remove,
  });

  final String title;
  final String message;
  final Future<void> Function() remove;

  @override
  State<_RemoveDialog> createState() => _RemoveDialogState();
}

class _RemoveDialogState extends State<_RemoveDialog> {
  bool _busy = false;
  String? _error;

  Future<void> _remove() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.remove();
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = removeErrorMessage(error);
      });
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: AlertDialog(
      scrollable: true,
      title: Text(widget.title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(widget.message),
          if (_error case final error?) ...[
            const SizedBox(height: 16),
            ErrorBanner(error),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: _busy ? null : _remove,
          child: Text(_busy ? 'Removing...' : 'Remove'),
        ),
      ],
    ),
  );
}
