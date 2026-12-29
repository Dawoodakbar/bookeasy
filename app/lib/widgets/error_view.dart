import 'package:material_ui/material_ui.dart';

import '../error_messages.dart';
import '../logic/retry_wait.dart';
import 'glass.dart';

/// Everything there is to say about one error.
class ErrorDetails extends StatelessWidget {
  const ErrorDetails(
    this.info, {
    super.key,
    this.waitIsOver = false,
    this.color,
    this.centered = false,
  });

  final ErrorInfo info;

  /// Whether the wait the server asked for has passed.
  final bool waitIsOver;
  final Color? color;
  final bool centered;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(color: color);
    final align = centered ? TextAlign.center : TextAlign.start;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: centered
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.start,
      children: [
        // Read out when it appears, and once more when the wait is over. The
        // seconds in between are only on the button, which is not read out.
        Semantics(
          container: true,
          liveRegion: true,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: centered
                ? CrossAxisAlignment.center
                : CrossAxisAlignment.start,
            children: [
              Text(
                waitIsOver ? canTryAgainMessage : info.message,
                style: style,
                textAlign: align,
              ),
              if (info.detail case final detail?)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(detail, style: style, textAlign: align),
                ),
            ],
          ),
        ),
        if (info.errorNumber case final number?)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: SelectableText(
              'Error number: $number',
              style: style,
              textAlign: align,
            ),
          ),
        if (info.developerHint case final hint?)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: SelectableText(
              hint,
              style: style.copyWith(fontStyle: FontStyle.italic),
              textAlign: align,
            ),
          ),
      ],
    );
  }
}

class ErrorBanner extends StatelessWidget {
  const ErrorBanner(
    this.info, {
    super.key,
    this.waitIsOver = false,
    this.actions = const [],
  });

  final ErrorInfo info;
  final bool waitIsOver;

  /// Buttons that may solve the problem.
  final List<(String label, VoidCallback onPressed)> actions;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onErrorContainer;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.errorContainer,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.error_outline, color: color),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ErrorDetails(info, waitIsOver: waitIsOver, color: color),
                for (final (label, onPressed) in actions)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: color,
                        backgroundColor: color.withValues(alpha: 0.1),
                      ),
                      onPressed: onPressed,
                      child: Text(label),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The text of a button that cannot be used for [seconds] more. The time ticks
/// for the eyes only; screen readers get a rounded time when they ask.
class WaitLabel extends StatelessWidget {
  const WaitLabel(this.label, {super.key, required this.seconds});

  final String label;
  final int seconds;

  @override
  Widget build(BuildContext context) {
    final time = '${seconds ~/ 60}:${'${seconds % 60}'.padLeft(2, '0')}';
    final spoken = seconds < 60 ? 'less than a minute' : waitText(seconds);
    return Text(
      'Wait $time',
      semanticsLabel: '$label. You can do this in $spoken',
    );
  }
}

/// An error in place of the content, with a Try again button that waits when
/// the server asked for that.
class ErrorView extends StatefulWidget {
  const ErrorView(
    this.info, {
    super.key,
    required this.onRetry,
    this.centered = true,
    this.note,
  });

  final ErrorInfo info;

  /// Null while trying again is not possible.
  final VoidCallback? onRetry;
  final bool centered;

  /// Shown between the error and the button.
  final String? note;

  @override
  State<ErrorView> createState() => _ErrorViewState();
}

class _ErrorViewState extends State<ErrorView> {
  late final _wait = RetryWait()..start(widget.info.wait);

  @override
  void didUpdateWidget(ErrorView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.info.wait != oldWidget.info.wait) _wait.start(widget.info.wait);
  }

  @override
  void dispose() {
    _wait.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _wait,
    builder: (context, _) {
      final ErrorView(:info, :centered) = widget;
      final waitIsOver = info.wait != null && !_wait.isWaiting;
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: centered
            ? CrossAxisAlignment.center
            : CrossAxisAlignment.start,
        children: [
          if (centered)
            ErrorDetails(info, waitIsOver: waitIsOver, centered: true)
          else
            ErrorBanner(info, waitIsOver: waitIsOver),
          if (widget.note case final note?)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(note, textAlign: TextAlign.center),
            ),
          const SizedBox(height: 16),
          if (_wait.isWaiting)
            FilledButton(
              onPressed: null,
              child: WaitLabel('Try again', seconds: _wait.secondsLeft),
            )
          else
            MainButton(
              label: 'Try again',
              onPressed: widget.onRetry,
              isWide: false,
            ),
        ],
      );
    },
  );
}
