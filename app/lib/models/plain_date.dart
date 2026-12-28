/// A calendar date with no time or time zone, so it can never shift by a day.
class PlainDate implements Comparable<PlainDate> {
  const PlainDate(this.year, this.month, this.day);

  /// Takes the date exactly as shown, for use with date pickers.
  PlainDate.fromDateTime(DateTime value)
    : this(value.year, value.month, value.day);

  /// Reads `YYYY-MM-DD`. Throws a [FormatException] for anything else.
  factory PlainDate.parse(String text) {
    final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(text);
    if (match != null) {
      final date = PlainDate(
        int.parse(match[1]!),
        int.parse(match[2]!),
        int.parse(match[3]!),
      );
      // DateTime rolls 31 February over to March, which reveals a bad date.
      if (PlainDate.fromDateTime(date._utc) == date) return date;
    }
    throw FormatException('Invalid date: $text');
  }

  final int year;
  final int month;
  final int day;

  // UTC days are always 24 hours, so counting them is safe.
  DateTime get _utc => DateTime.utc(year, month, day);

  /// For date pickers only.
  DateTime toDateTime() => DateTime(year, month, day);

  PlainDate addDays(int days) =>
      PlainDate.fromDateTime(DateTime.utc(year, month, day + days));

  /// How many days from this date up to and including [end].
  int daysThrough(PlainDate end) => end._utc.difference(_utc).inDays + 1;

  bool isBefore(PlainDate other) => compareTo(other) < 0;

  /// The first day of the week this date is in.
  PlainDate get monday => addDays(DateTime.monday - _utc.weekday);

  /// Such as `Mon 4 Jan 2027`.
  String get label => '$weekdayLabel $dayAndMonth $year';

  /// Such as `Mon`.
  String get weekdayLabel => _weekdays[_utc.weekday - 1];

  /// Such as `4 Jan`.
  String get dayAndMonth => '$day ${_months[month - 1]}';

  static const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  static const _months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];

  @override
  int compareTo(PlainDate other) => _utc.compareTo(other._utc);

  @override
  bool operator ==(Object other) =>
      other is PlainDate &&
      other.year == year &&
      other.month == month &&
      other.day == day;

  @override
  int get hashCode => Object.hash(year, month, day);

  /// `YYYY-MM-DD`, as the API expects.
  @override
  String toString() =>
      '${'$year'.padLeft(4, '0')}-${'$month'.padLeft(2, '0')}-'
      '${'$day'.padLeft(2, '0')}';
}
