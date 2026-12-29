import 'package:material_ui/material_ui.dart';

import '../api/api_exception.dart';
import '../error_messages.dart';
import '../logic/retry_wait.dart';
import '../logic/unexpected_errors.dart';
import 'app_dialog.dart';
import 'error_view.dart';

// Dialogs open inside the nearest navigator, so that they disappear together
// with the owner area when the session ends.

/// [maybeSaved] is true when a save got no clear answer, so nobody knows
/// whether it worked.
Future<bool> confirmDiscard(
  BuildContext context, {
  required bool maybeSaved,
  String maybeMessage = maybeSavedMessage,
  String stayLabel = 'Keep editing',
}) async =>
    await showDialog<bool>(
      context: context,
      useRootNavigator: false,
      builder: (context) => AppDialog(
        title: maybeSaved
            ? 'Leave without a clear answer?'
            : 'Discard your changes?',
        content: Text(maybeSaved ? maybeMessage : notSavedMessage),
        buttons: [
          (
            label: Text(stayLabel),
            onPressed: () => Navigator.pop(context, false),
            kind: DialogButtonKind.plain,
          ),
          (
            label: Text(maybeSaved ? 'Leave' : 'Discard'),
            onPressed: () => Navigator.pop(context, true),
            kind: DialogButtonKind.dangerous,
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
  ErrorInfo Function(ApiException error) describe = removeError,
  String keepLabel = 'Cancel',
  String removeLabel = 'Remove',
  String busyLabel = 'Removing...',
}) async =>
    await showDialog<bool>(
      context: context,
      useRootNavigator: false,
      builder: (_) => _RemoveDialog(
        title: title,
        message: message,
        remove: remove,
        describe: describe,
        keepLabel: keepLabel,
        removeLabel: removeLabel,
        busyLabel: busyLabel,
      ),
    ) ??
    false;

class _RemoveDialog extends StatefulWidget {
  const _RemoveDialog({
    required this.title,
    required this.message,
    required this.remove,
    required this.describe,
    required this.keepLabel,
    required this.removeLabel,
    required this.busyLabel,
  });

  final String title;
  final String message;
  final Future<void> Function() remove;
  final ErrorInfo Function(ApiException error) describe;
  final String keepLabel;
  final String removeLabel;
  final String busyLabel;

  @override
  State<_RemoveDialog> createState() => _RemoveDialogState();
}

class _RemoveDialogState extends State<_RemoveDialog> {
  final _wait = RetryWait();
  bool _busy = false;
  ErrorInfo? _error;

  @override
  void dispose() {
    _wait.dispose();
    super.dispose();
  }

  Future<void> _remove() async {
    if (_busy || _wait.isWaiting) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.remove();
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (error) {
      _fail(error);
    } catch (error, stack) {
      logUnexpected(error, stack, during: 'while removing');
      _fail(const ApiException(ApiErrorKind.app));
    }
  }

  void _fail(ApiException error) {
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = widget.describe(error);
    });
    _wait.start(_error!.wait);
  }

  @override
  Widget build(BuildContext context) =>
      ListenableBuilder(listenable: _wait, builder: (_, _) => _dialog(context));

  Widget _dialog(BuildContext context) {
    final isFinal = _error?.isFinal ?? false;
    return PopScope(
      canPop: !_busy,
      child: AppDialog(
        title: widget.title,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.message),
            if (_error case final error?) ...[
              const SizedBox(height: 16),
              ErrorBanner(
                error,
                waitIsOver: error.wait != null && !_wait.isWaiting,
              ),
            ],
          ],
        ),
        buttons: [
          (
            label: Text(_error == null ? widget.keepLabel : 'Close'),
            onPressed: _busy ? null : () => Navigator.pop(context, false),
            kind: DialogButtonKind.plain,
          ),
          if (!isFinal)
            (
              onPressed: _busy || _wait.isWaiting ? null : _remove,
              kind: DialogButtonKind.dangerous,
              label: _wait.isWaiting
                  ? WaitLabel(widget.removeLabel, seconds: _wait.secondsLeft)
                  : Text(
                      _busy
                          ? widget.busyLabel
                          : _error?.canRetry ?? false
                          ? 'Try again'
                          : widget.removeLabel,
                    ),
            ),
        ],
      ),
    );
  }
}
