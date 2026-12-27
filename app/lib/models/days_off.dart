import 'plain_date.dart';

/// Whole days off, with both dates included.
class DaysOff {
  const DaysOff({
    required this.id,
    required this.startDate,
    required this.endDate,
    this.appointmentCount,
  });

  /// Throws a [FormatException] when the data does not match docs/api.md.
  factory DaysOff.fromJson(Object? json, {int? appointmentCount}) =>
      switch (json) {
        {
          'id': final String id,
          'startDate': final String start,
          'endDate': final String end,
        } =>
          DaysOff(
            id: id,
            startDate: PlainDate.parse(start),
            endDate: PlainDate.parse(end),
            appointmentCount: appointmentCount,
          ),
        _ => throw const FormatException('Invalid days off'),
      };

  final String id;
  final PlainDate startDate;
  final PlainDate endDate;

  /// How many upcoming appointments touch these days. Only the answer to
  /// adding them says so; otherwise it is null.
  final int? appointmentCount;

  String get label => startDate == endDate
      ? startDate.label
      : '${startDate.label} to ${endDate.label}';
}
