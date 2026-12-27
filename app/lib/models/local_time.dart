final _time = RegExp(r'^([01]\d|2[0-3]):([0-5]\d)$');

/// Reads `HH:MM` as minutes after midnight. Throws a [FormatException] for
/// anything else.
int parseLocalTime(String text) {
  final match = _time.firstMatch(text);
  if (match == null) throw FormatException('Invalid time: $text');
  return int.parse(match[1]!) * 60 + int.parse(match[2]!);
}

String formatLocalTime(int minutes) =>
    '${'${minutes ~/ 60}'.padLeft(2, '0')}:'
    '${'${minutes % 60}'.padLeft(2, '0')}';
