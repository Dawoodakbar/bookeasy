import '../models/work_period.dart';
import 'business_validators.dart';

/// Index 0 is Sunday, as in docs/api.md.
const weekdayNames = [
  'Sunday',
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
];

/// The order days are shown in.
const displayedWeekdays = [1, 2, 3, 4, 5, 6, 0];

const _lastMinute = 23 * 60 + 59;

/// Changes to a week of working hours before they are saved. Each method
/// returns a new list.
extension WeekEditing on List<WorkPeriod> {
  List<WorkPeriod> onDay(int weekday) => [
    for (final period in this)
      if (period.weekday == weekday) period,
  ];

  /// Adds 9 to 5 on a closed day, or an hour after the last period.
  List<WorkPeriod> withNewPeriod(int weekday) {
    final day = sortPeriods(onDay(weekday));
    if (day.isEmpty) {
      return [
        ...this,
        WorkPeriod(weekday: weekday, start: 9 * 60, end: 17 * 60),
      ];
    }
    final start = day.last.end;
    final end = start + 60 > _lastMinute ? _lastMinute : start + 60;
    return [...this, WorkPeriod(weekday: weekday, start: start, end: end)];
  }

  List<WorkPeriod> replacing(WorkPeriod old, WorkPeriod? replacement) {
    final index = indexWhere((period) => identical(period, old));
    return [...take(index), ?replacement, ...skip(index + 1)];
  }

  /// Makes every day in [targets] the same as [source].
  List<WorkPeriod> copyingDay(int source, Set<int> targets) => [
    for (final period in this)
      if (!targets.contains(period.weekday)) period,
    for (final target in targets)
      for (final period in onDay(source)) period.copyWith(weekday: target),
  ];
}
