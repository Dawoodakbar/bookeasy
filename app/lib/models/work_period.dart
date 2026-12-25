/// One stretch of work on a weekday, in the practice's local time.
class WorkPeriod {
  const WorkPeriod({
    required this.weekday,
    required this.start,
    required this.end,
  });

  /// Throws a [FormatException] when the data does not match docs/api.md.
  factory WorkPeriod.fromJson(Object? json) => switch (json) {
    {
      'weekday': final int weekday,
      'startTime': final String start,
      'endTime': final String end,
    }
        when weekday >= 0 && weekday <= 6 =>
      WorkPeriod(
        weekday: weekday,
        start: _parseTime(start),
        end: _parseTime(end),
      ),
    _ => throw const FormatException('Invalid working hours'),
  };

  /// 0 is Sunday.
  final int weekday;

  /// Minutes after midnight.
  final int start;
  final int end;

  Map<String, Object?> toJson() => {
    'weekday': weekday,
    'startTime': _formatTime(start),
    'endTime': _formatTime(end),
  };

  WorkPeriod copyWith({int? weekday, int? start, int? end}) => WorkPeriod(
    weekday: weekday ?? this.weekday,
    start: start ?? this.start,
    end: end ?? this.end,
  );

  @override
  bool operator ==(Object other) =>
      other is WorkPeriod &&
      other.weekday == weekday &&
      other.start == start &&
      other.end == end;

  @override
  int get hashCode => Object.hash(weekday, start, end);

  static final _time = RegExp(r'^([01]\d|2[0-3]):([0-5]\d)$');

  static int _parseTime(String text) {
    final match = _time.firstMatch(text);
    if (match == null) throw FormatException('Invalid time: $text');
    return int.parse(match[1]!) * 60 + int.parse(match[2]!);
  }

  static String _formatTime(int minutes) =>
      '${'${minutes ~/ 60}'.padLeft(2, '0')}:'
      '${'${minutes % 60}'.padLeft(2, '0')}';
}
