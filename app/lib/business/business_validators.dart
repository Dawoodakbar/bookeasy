import '../models/plain_date.dart';
import '../models/work_period.dart';
import 'money.dart';

// Limits from docs/api.md.
const maxNameLength = 100;
const maxAddressLength = 200;
const maxPhoneLength = 30;
const minPhoneDigits = 5;
const minDuration = 5;
const maxDuration = 480;
const durationStep = 5;
const maxServicesPerStaff = 100;
const maxPeriodsPerDay = 6;
const maxDaysOff = 366;

String? _validateText(String? value, String emptyMessage, int maxLength) {
  final text = (value ?? '').trim();
  if (text.isEmpty) return emptyMessage;
  return text.length > maxLength ? 'Use at most $maxLength characters' : null;
}

String? validateItemName(String? value) =>
    _validateText(value, 'Enter a name', maxNameLength);

/// Optional. The server has the same rule.
String? validatePhone(String? value) {
  final text = (value ?? '').trim();
  final isPhone =
      text.length <= maxPhoneLength &&
      RegExp(r'^[\d+\-(). /]*$').hasMatch(text) &&
      text.replaceAll(RegExp(r'\D'), '').length >= minPhoneDigits;
  return text.isEmpty || isPhone
      ? null
      : 'Enter a phone number like 0300 1234567, or leave it empty';
}

String? validateAddress(String? value) =>
    _validateText(value, 'Enter the address', maxAddressLength);

int? parseDuration(String text) =>
    RegExp(r'^\d{1,4}$').hasMatch(text.trim()) ? int.parse(text.trim()) : null;

String? validateDuration(String? value) {
  final minutes = parseDuration(value ?? '');
  if (minutes == null) return 'Enter the minutes, such as 30';
  if (minutes < minDuration || minutes > maxDuration) {
    return 'Use $minDuration to $maxDuration minutes';
  }
  return minutes % durationStep == 0
      ? null
      : 'Use steps of $durationStep minutes, such as 30 or 45';
}

String? validatePrice(String? value) {
  final cents = parsePriceCents(value ?? '');
  if (cents == null) return 'Enter an amount, such as 2,500 or 49.99';
  return cents > maxPriceCents
      ? 'Use at most ${formatAmount(maxPriceCents)}'
      : null;
}

/// Checks the periods of one day. Periods may touch, but not overlap.
String? validateDay(List<WorkPeriod> periods) {
  if (periods.length > maxPeriodsPerDay) {
    return 'Use at most $maxPeriodsPerDay periods a day';
  }
  if (periods.any((period) => period.end <= period.start)) {
    return 'The end must be after the start, on the same day';
  }
  final sorted = sortPeriods(periods);
  for (var i = 1; i < sorted.length; i++) {
    if (sorted[i].start < sorted[i - 1].end) return 'These times overlap';
  }
  return null;
}

List<WorkPeriod> sortPeriods(Iterable<WorkPeriod> periods) =>
    [...periods]..sort(
      (a, b) => a.weekday != b.weekday
          ? a.weekday.compareTo(b.weekday)
          : a.start.compareTo(b.start),
    );

/// The server also refuses dates that are over, because only it knows today's
/// date at the practice.
String? validateDaysOff(PlainDate? start, PlainDate? end) {
  if (start == null || end == null) return 'Choose both dates';
  if (end.isBefore(start)) return 'The last day is before the first day';
  return start.daysThrough(end) > maxDaysOff
      ? 'Use at most $maxDaysOff days'
      : null;
}
