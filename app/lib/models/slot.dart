import 'local_time.dart';
import 'plain_date.dart';

/// A time when a service can start.
class Slot {
  const Slot({
    required this.startsAt,
    required this.startTime,
    required this.staffIds,
  });

  /// Throws a [FormatException] when the data does not match docs/api.md.
  factory Slot.fromJson(Object? json) => switch (json) {
    {
      'startsAt': final String startsAt,
      'startTime': final String startTime,
      'staffIds': final List<dynamic> staffIds,
    }
        when startsAt.endsWith('Z') && staffIds.every((id) => id is String) =>
      Slot(
        startsAt: DateTime.parse(startsAt),
        startTime: parseLocalTime(startTime),
        staffIds: [...staffIds.cast()],
      ),
    _ => throw const FormatException('Invalid slot'),
  };

  /// The exact moment, in UTC. It identifies the slot and is never shown,
  /// because this device may be in another time zone than the practice.
  final DateTime startsAt;

  /// Minutes after midnight at the practice. This is what people see.
  final int startTime;

  /// Who is free then.
  final List<String> staffIds;
}

/// The answer for a range of days.
class SlotRange {
  const SlotRange({
    required this.today,
    required this.lastDate,
    required this.days,
  });

  /// Days after [lastDate] are listed without times, but they open later, so
  /// they do not count as loaded.
  SlotRange._loaded(this.today, this.lastDate, Map<PlainDate, List<Slot>> days)
    : days = {
        for (final MapEntry(key: date, value: slots) in days.entries)
          if (!lastDate.isBefore(date)) date: slots,
      };

  /// Throws a [FormatException] when the data does not match docs/api.md.
  factory SlotRange.fromJson(Object? json) => switch (json) {
    {
      'today': final String today,
      'lastDate': final String lastDate,
      'days': final List<dynamic> days,
    } =>
      SlotRange._loaded(
        PlainDate.parse(today),
        PlainDate.parse(lastDate),
        Map.fromEntries(days.map(_day)),
      ),
    _ => throw const FormatException('Invalid slots'),
  };

  static MapEntry<PlainDate, List<Slot>> _day(Object? json) => switch (json) {
    {'date': final String date, 'slots': final List<dynamic> slots} => MapEntry(
      PlainDate.parse(date),
      [for (final slot in slots) Slot.fromJson(slot)],
    ),
    _ => throw const FormatException('Invalid day'),
  };

  /// Today at the practice, and the last day that can be booked.
  final PlainDate today;
  final PlainDate lastDate;

  /// Every loaded day. A day that is missing has not been loaded.
  final Map<PlainDate, List<Slot>> days;

  SlotRange mergedWith(SlotRange newer) => SlotRange(
    today: newer.today,
    lastDate: newer.lastDate,
    days: {...days, ...newer.days},
  );
}
