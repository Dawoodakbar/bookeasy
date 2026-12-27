import 'package:material_ui/material_ui.dart';

import '../../browse/slots_controller.dart';
import '../../models/plain_date.dart';

/// Seven days with a mark on those that have free times.
class WeekStrip extends StatelessWidget {
  const WeekStrip({super.key, required this.slots});

  final SlotsController slots;

  @override
  Widget build(BuildContext context) {
    final week = slots.week;
    if (week.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            IconButton(
              onPressed: slots.hasPreviousWeek ? slots.showPreviousWeek : null,
              tooltip: 'Earlier days',
              icon: const Icon(Icons.chevron_left),
            ),
            Expanded(
              child: Text(
                '${week.first.dayAndMonth} to ${week.last.dayAndMonth} '
                '${week.last.year}',
                textAlign: TextAlign.center,
              ),
            ),
            IconButton(
              onPressed: slots.hasNextWeek ? slots.showNextWeek : null,
              tooltip: 'Later days',
              icon: const Icon(Icons.chevron_right),
            ),
          ],
        ),
        const SizedBox(height: 8),
        LayoutBuilder(
          builder: (context, constraints) {
            const gap = 4.0;
            final scale = MediaQuery.textScalerOf(context).scale(1);
            // Large text on a small screen needs two rows.
            final columns = constraints.maxWidth >= 7 * 40 * scale ? 7 : 4;
            final width =
                (constraints.maxWidth - gap * (columns - 1)) / columns;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final date in week)
                  SizedBox(
                    // A little less, so that rounding never wraps a day.
                    width: width - 0.01,
                    child: _Day(
                      date: date,
                      hasTimes: slots.slotsOn(date)?.isNotEmpty,
                      failed: slots.moreError != null,
                      selected: date == slots.selected,
                      onTap: () => slots.select(date),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _Day extends StatelessWidget {
  const _Day({
    required this.date,
    required this.hasTimes,
    required this.failed,
    required this.selected,
    required this.onTap,
  });

  final PlainDate date;

  /// Null while it is not known.
  final bool? hasTimes;

  /// Whether loading failed, for days that are not known.
  final bool failed;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final (background, foreground) = selected
        ? (colors.primary, colors.onPrimary)
        : hasTimes ?? false
        ? (colors.surface, colors.onSurface)
        : (colors.surfaceContainerLow, colors.onSurfaceVariant);
    final status = switch (hasTimes) {
      true => 'has free times',
      false => 'no free times',
      null => failed ? 'not loaded' : 'loading',
    };
    return Semantics(
      container: true,
      button: true,
      selected: selected,
      label: '${date.label}, $status',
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
                  child: switch (hasTimes) {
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
