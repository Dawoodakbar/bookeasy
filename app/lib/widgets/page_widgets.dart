import 'dart:math';

import 'package:material_ui/material_ui.dart';

/// A page runs on below glass bars, so it needs this much more room to scroll
/// clear of them. The [context] has to be inside the page.
EdgeInsets clearOfBars(BuildContext context) {
  final EdgeInsets(:top, :bottom) = MediaQuery.paddingOf(context);
  return EdgeInsets.only(top: top, bottom: bottom);
}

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
      edgeOffset: MediaQuery.paddingOf(context).top,
      child: _scrolling(context, const AlwaysScrollableScrollPhysics()),
    ),
    null => _scrolling(context, null),
  };

  // As tall as the screen, so pulling down in the empty space works too.
  Widget _scrolling(BuildContext context, ScrollPhysics? physics) => SafeArea(
    top: false,
    bottom: false,
    child: SizedBox.expand(
      child: SingleChildScrollView(
        physics: physics,
        padding: const EdgeInsets.all(16) + clearOfBars(context),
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
          padding: const EdgeInsets.all(16),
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

/// As many columns of the same width as fit.
class EvenGrid extends StatelessWidget {
  const EvenGrid({super.key, required this.minWidth, required this.children});

  /// Of one column at the normal text size.
  final double minWidth;
  final List<Widget> children;

  static const _gap = 8.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final least = MediaQuery.textScalerOf(context).scale(minWidth);
      final columns = max(1, (constraints.maxWidth + _gap) ~/ (least + _gap));
      final width = (constraints.maxWidth - _gap * (columns - 1)) / columns;
      return Wrap(
        spacing: _gap,
        runSpacing: _gap,
        children: [
          for (final child in children)
            // A little less, so that rounding never wraps a column.
            SizedBox(width: width - 0.01, child: child),
        ],
      );
    },
  );
}

/// Things that belong together.
class ContentCard extends StatelessWidget {
  const ContentCard({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Card.outlined(
    margin: EdgeInsets.zero,
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    ),
  );
}

/// A read-only list of labels and values.
class DetailsList extends StatelessWidget {
  const DetailsList(this.details, {super.key});

  final List<(String label, String value)> details;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.onSurfaceVariant;
    return ContentCard(
      children: [
        for (final (i, (label, value)) in details.indexed) ...[
          if (i > 0) const Divider(height: 17),
          MergeSemantics(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: theme.textTheme.bodyMedium?.copyWith(color: color),
                ),
                Text(value, style: theme.textTheme.titleMedium),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
