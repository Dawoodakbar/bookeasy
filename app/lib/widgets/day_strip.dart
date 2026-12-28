import 'package:material_ui/material_ui.dart';

import '../models/plain_date.dart';

/// Whether a day has something, or null while that is not known, and the same
/// in words for screen readers.
typedef DayMark = ({bool? isMarked, String label});

/// The days of a week, with a mark on those that have something.
class DayStrip extends StatelessWidget {
  const DayStrip({
    super.key,
    required this.days,
    required this.selected,
    required this.markOf,
    required this.onSelect,
  });

  final List<PlainDate> days;
  final PlainDate? selected;
  final DayMark Function(PlainDate date) markOf;
  final ValueChanged<PlainDate> onSelect;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      const gap = 4.0;
      final scale = MediaQuery.textScalerOf(context).scale(1);
      // Large text on a small screen needs two rows.
      final columns = constraints.maxWidth >= 7 * 40 * scale ? 7 : 4;
      final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [
          for (final date in days)
            SizedBox(
              // A little less, so that rounding never wraps a day.
              width: width - 0.01,
              child: _Day(
                date: date,
                mark: markOf(date),
                selected: date == selected,
                onTap: () => onSelect(date),
              ),
            ),
        ],
      );
    },
  );
}

/// Such as `4 Jan to 10 Jan 2027`, between two arrows.
class WeekHeader extends StatelessWidget {
  const WeekHeader({
    super.key,
    required this.days,
    required this.previousLabel,
    required this.nextLabel,
    required this.onPrevious,
    required this.onNext,
  });

  final List<PlainDate> days;
  final String previousLabel;
  final String nextLabel;

  /// Null when there is nothing that way.
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      IconButton(
        onPressed: onPrevious,
        tooltip: previousLabel,
        icon: const Icon(Icons.chevron_left),
      ),
      Expanded(
        child: Text(
          '${days.first.dayAndMonth} to ${days.last.dayAndMonth} '
          '${days.last.year}',
          textAlign: TextAlign.center,
        ),
      ),
      IconButton(
        onPressed: onNext,
        tooltip: nextLabel,
        icon: const Icon(Icons.chevron_right),
      ),
    ],
  );
}

class _Day extends StatelessWidget {
  const _Day({
    required this.date,
    required this.mark,
    required this.selected,
    required this.onTap,
  });

  final PlainDate date;

  final DayMark mark;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final (background, foreground) = selected
        ? (colors.primary, colors.onPrimary)
        : mark.isMarked ?? false
        ? (colors.surface, colors.onSurface)
        : (colors.surfaceContainerLow, colors.onSurfaceVariant);
    return Semantics(
      container: true,
      button: true,
      selected: selected,
      label: '${date.label}, ${mark.label}',
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        color: background,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: selected ? colors.primary : colors.outlineVariant,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              children: [
                Text(
                  date.weekdayLabel,
                  maxLines: 1,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: foreground,
                  ),
                ),
                Text(
                  '${date.day}',
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: foreground,
                  ),
                ),
                // The shape differs too, not only the color.
                SizedBox(
                  height: 10,
                  child: switch (mark.isMarked) {
                    true => Icon(Icons.circle, size: 8, color: foreground),
                    false => Icon(Icons.remove, size: 10, color: foreground),
                    null => null,
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
