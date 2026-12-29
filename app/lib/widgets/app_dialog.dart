import 'package:material_ui/material_ui.dart';

import 'glass.dart';

/// A button in an [AppDialog].
typedef DialogButton = ({
  Widget label,
  VoidCallback? onPressed,
  DialogButtonKind kind,
});

enum DialogButtonKind { plain, main, dangerous }

/// A question or a message above the page, on glass where iOS has it.
///
/// It is a page of our own and not the one from iOS, because it has to show
/// errors, and has to disappear with the page below when the login ends.
class AppDialog extends StatelessWidget {
  const AppDialog({
    super.key,
    required this.title,
    required this.content,
    required this.buttons,
  });

  final String title;
  final Widget content;
  final List<DialogButton> buttons;

  @override
  Widget build(BuildContext context) {
    if (!hasGlass) {
      return AlertDialog(
        scrollable: true,
        title: Text(title),
        content: content,
        actions: [
          for (final (:label, :onPressed, :kind) in buttons)
            TextButton(
              style: kind == DialogButtonKind.dangerous
                  ? TextButton.styleFrom(
                      foregroundColor: Theme.of(context).colorScheme.error,
                    )
                  : null,
              onPressed: onPressed,
              child: label,
            ),
        ],
      );
    }
    final theme = Theme.of(context);
    final sideBySide =
        buttons.length == 2 && MediaQuery.textScalerOf(context).scale(10) <= 13;
    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      constraints: const BoxConstraints(maxWidth: 380),
      child: GlassPanel(
        child: Material(
          type: MaterialType.transparency,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Semantics(
                  header: true,
                  child: Text(title, style: theme.textTheme.titleLarge),
                ),
                const SizedBox(height: 8),
                DefaultTextStyle.merge(
                  style: theme.textTheme.bodyLarge,
                  child: content,
                ),
                const SizedBox(height: 24),
                if (sideBySide)
                  Row(
                    spacing: 12,
                    children: [
                      for (final button in buttons)
                        Expanded(child: _button(theme, button)),
                    ],
                  )
                else
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 8,
                    // The most important one on top.
                    children: [
                      for (final button in buttons.reversed)
                        _button(theme, button),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static Widget _button(ThemeData theme, DialogButton button) {
    final colors = theme.colorScheme;
    final (background, foreground) = switch (button.kind) {
      DialogButtonKind.plain => (
        colors.onSurface.withValues(alpha: 0.08),
        colors.onSurface,
      ),
      DialogButtonKind.main => (colors.primary, colors.onPrimary),
      DialogButtonKind.dangerous => (
        colors.onSurface.withValues(alpha: 0.08),
        colors.error,
      ),
    };
    return FilledButton(
      style: FilledButton.styleFrom(
        minimumSize: const Size(64, 48),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        backgroundColor: background,
        foregroundColor: foreground,
      ),
      onPressed: button.onPressed,
      child: DefaultTextStyle.merge(
        textAlign: TextAlign.center,
        child: button.label,
      ),
    );
  }
}
