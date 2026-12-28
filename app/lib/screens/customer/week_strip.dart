import 'package:material_ui/material_ui.dart';

import '../../browse/slots_controller.dart';
import '../../models/plain_date.dart';
import '../../widgets/day_strip.dart';

/// Seven days with a mark on those that have free times.
class WeekStrip extends StatelessWidget {
  const WeekStrip({super.key, required this.slots});

  final SlotsController slots;

  DayMark _markOf(PlainDate date) {
    final hasTimes = slots.slotsOn(date)?.isNotEmpty;
    return (
      isMarked: hasTimes,
      label: switch (hasTimes) {
        true => 'has free times',
        false => 'no free times',
        null => slots.moreError != null ? 'not loaded' : 'loading',
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final week = slots.week;
    if (week.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        WeekHeader(
          days: week,
          previousLabel: 'Earlier days',
          nextLabel: 'Later days',
          onPrevious: slots.hasPreviousWeek ? slots.showPreviousWeek : null,
          onNext: slots.hasNextWeek ? slots.showNextWeek : null,
        ),
        const SizedBox(height: 8),
        DayStrip(
          days: week,
          selected: slots.selected,
          markOf: _markOf,
          onSelect: slots.select,
        ),
      ],
    );
  }
}
