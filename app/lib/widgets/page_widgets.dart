import 'package:material_ui/material_ui.dart';

/// A scrolling page with a comfortable width on large screens.
class PageBody extends StatelessWidget {
  const PageBody({
    super.key,
    required this.children,
    this.onRefresh,
    this.maxWidth = 720,
  });

  final List<Widget> children;

  /// Called on pull down.
  final Future<void> Function()? onRefresh;
  final double maxWidth;

  @override
  Widget build(BuildContext context) => switch (onRefresh) {
    final onRefresh? => RefreshIndicator(
      onRefresh: onRefresh,
      child: _scrolling(const AlwaysScrollableScrollPhysics()),
    ),
    null => _scrolling(null),
  };

  // As tall as the screen, so pulling down in the empty space works too.
  Widget _scrolling(ScrollPhysics? physics) => SafeArea(
    top: false,
    child: SizedBox.expand(
      child: SingleChildScrollView(
        physics: physics,
        padding: const EdgeInsets.all(16),
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: children,
            ),
          ),
        ),
      ),
    ),
  );
}

/// A heading with an optional button, which moves below when space is tight.
class SectionHeader extends StatelessWidget {
  const SectionHeader(this.title, {super.key, this.action});

  final String title;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 12,
      runSpacing: 8,
      children: [
        Semantics(
          header: true,
          child: Text(title, style: Theme.of(context).textTheme.titleLarge),
        ),
        ?action,
      ],
    ),
  );
}

/// Explains an empty list, or the next step, with a button that goes there.
class HintCard extends StatelessWidget {
  const HintCard({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.actionLabel,
    this.onAction,
    this.announce = false,
  });

  final IconData icon;
  final String title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  /// Lets screen readers say it as soon as it appears. This has to be inside
  /// the card: around it, the card would hide its text from the announcement.
  final bool announce;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card.outlined(
      margin: EdgeInsets.zero,
      child: Semantics(
        liveRegion: announce,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: theme.colorScheme.primary),
              const SizedBox(height: 12),
              Text(title, style: theme.textTheme.titleMedium),
              const SizedBox(height: 4),
              Text(message),
              if (actionLabel case final label?) ...[
                const SizedBox(height: 16),
                FilledButton.tonal(onPressed: onAction, child: Text(label)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// A read-only list of labels and values.
class DetailsList extends StatelessWidget {
  const DetailsList(this.details, {super.key});

  final List<(String label, String value)> details;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (final (label, value) in details)
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(label, style: Theme.of(context).textTheme.labelLarge),
          subtitle: Text(value, style: Theme.of(context).textTheme.bodyLarge),
        ),
    ],
  );
}
