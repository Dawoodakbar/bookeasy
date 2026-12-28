import 'plain_date.dart';

/// How many appointments start in one hour of one weekday.
typedef HourCount = ({int weekday, int hour, int count});

/// Counts of appointments that start in a period, on the practice's clock.
class Stats {
  const Stats({
    required this.today,
    required this.from,
    required this.to,
    required this.total,
    required this.completed,
    required this.noShow,
    required this.notMarked,
    required this.upcoming,
    required this.cancelled,
    required this.firstNotMarked,
    required this.hours,
  });

  /// Throws a [FormatException] when the data does not match docs/api.md.
  factory Stats.fromJson(Object? json) => switch (json) {
    {
      'today': final String today,
      'from': final String from,
      'to': final String to,
      'bookings': {
        'total': final int total,
        'completed': final int completed,
        'noShow': final int noShow,
        'notMarked': final int notMarked,
        'upcoming': final int upcoming,
        'cancelled': final int cancelled,
      },
      'firstNotMarked': final String? firstNotMarked,
      'hours': final List<dynamic> hours,
    } =>
      Stats(
        today: PlainDate.parse(today),
        from: PlainDate.parse(from),
        to: PlainDate.parse(to),
        total: total,
        completed: completed,
        noShow: noShow,
        notMarked: notMarked,
        upcoming: upcoming,
        cancelled: cancelled,
        firstNotMarked: firstNotMarked == null
            ? null
            : PlainDate.parse(firstNotMarked),
        hours: [for (final item in hours) _hour(item)],
      ),
    _ => throw const FormatException('Invalid stats'),
  };

  static HourCount _hour(Object? json) => switch (json) {
    {
      'weekday': final int weekday,
      'hour': final int hour,
      'count': final int count,
    }
        when weekday >= 0 && weekday <= 6 && hour >= 0 && hour <= 23 =>
      (weekday: weekday, hour: hour, count: count),
    _ => throw const FormatException('Invalid hour'),
  };

  /// Today at the practice.
  final PlainDate today;

  /// Both are included.
  final PlainDate from;
  final PlainDate to;

  /// Without the cancelled ones.
  final int total;
  final int completed;
  final int noShow;

  /// Over, but nobody has said yet whether the person came.
  final int notMarked;

  /// The day of the earliest of these.
  final PlainDate? firstNotMarked;
  final int upcoming;
  final int cancelled;

  /// Weekday 0 is Sunday. Hours with none are left out.
  final List<HourCount> hours;

  /// Of the visits that were marked, or null when none were.
  double? get noShowShare {
    final marked = completed + noShow;
    return marked == 0 ? null : noShow / marked;
  }

  /// Whether every weekday is in the period equally often.
  bool get hasWholeWeeks => from.daysThrough(to) % 7 == 0;

  int onWeekday(int weekday) => _sum((item) => item.weekday == weekday);
  int inHour(int hour) => _sum((item) => item.hour == hour);

  int _sum(bool Function(HourCount item) test) =>
      hours.where(test).fold(0, (total, item) => total + item.count);

  /// From the first hour with bookings to the last, with the quiet ones.
  List<int> get hourRange {
    if (hours.isEmpty) return const [];
    final all = [for (final item in hours) item.hour]..sort();
    return [for (var hour = all.first; hour <= all.last; hour++) hour];
  }

  /// The busiest hour of the week, or null when nothing stands out.
  HourCount? get busiest {
    if (hours.isEmpty) return null;
    final sorted = [...hours]..sort((a, b) => b.count.compareTo(a.count));
    final isTie = sorted.length > 1 && sorted[1].count == sorted.first.count;
    return isTie ? null : sorted.first;
  }
}
