import 'package:bookeasy/business/business_validators.dart';
import 'package:bookeasy/business/money.dart';
import 'package:bookeasy/business/timezones.dart';
import 'package:bookeasy/business/week.dart';
import 'package:bookeasy/models/plain_date.dart';
import 'package:bookeasy/models/service.dart';
import 'package:bookeasy/models/work_period.dart';
import 'package:flutter_test/flutter_test.dart';

WorkPeriod period(int weekday, int startHour, int endHour) =>
    WorkPeriod(weekday: weekday, start: startHour * 60, end: endHour * 60);

void main() {
  test('prices are read exactly', () {
    for (final (text, cents) in [
      ('2,500', 250000),
      ('2500', 250000),
      (' 49.99 ', 4999),
      ('49.9', 4990),
      ('0', 0),
      ('0.05', 5),
      ('1.10', 110),
      ('19.99', 1999),
      ('4.35', 435), // 4.35 * 100 is 434.99999999999994
      ('1.15', 115), // 1.15 * 100 is 114.99999999999999
      ('007', 700),
      ('49,99', 4999), // Keypads without a dot
      ('49,9', 4990),
      ('1,2', 120),
      ('2500,50', 250050),
      ('2,50,000', 25000000), // Indian grouping
      ('1,000,000.00', 100000000),
    ]) {
      expect(parsePriceCents(text), cents, reason: text);
      expect(validatePrice(text), isNull, reason: text);
    }
  });

  test('unclear prices are refused', () {
    for (final text in [
      '',
      '-5',
      '1.999',
      '1,234,56',
      '49,99.5',
      '49,',
      ',99',
      '1.2.3',
      '5.',
      '.5', //
      'PKR 5', '1e3', '1 000', '1,000,000.01', '9' * 40,
    ]) {
      expect(validatePrice(text), isNotNull, reason: text);
    }
  });

  test('prices are shown the way they are typed', () {
    for (final cents in [0, 5, 4999, 250000, 25000050, 100000000]) {
      expect(parsePriceCents(formatAmount(cents)), cents);
    }
    expect(formatPrice(250000, 'PKR'), 'PKR 2,500');
    expect(formatPrice(4999, 'USD'), 'USD 49.99');
    expect(formatPrice(100000000, 'USD'), 'USD 1,000,000');
  });

  test('durations are 5 to 480 in steps of 5', () {
    expect(validateDuration('5'), isNull);
    expect(validateDuration('480'), isNull);
    for (final text in ['', '0', '4', '7', '485', '-5', '30.5', 'x']) {
      expect(validateDuration(text), isNotNull, reason: text);
    }
  });

  test('names and addresses follow the limits after trimming', () {
    expect(validateItemName('  '), isNotNull);
    expect(validateItemName(' ${'a' * 100} '), isNull);
    expect(validateItemName('a' * 101), isNotNull);
    expect(validateAddress('a' * 200), isNull);
    expect(validateAddress('a' * 201), isNotNull);
  });

  test('periods may touch but not overlap', () {
    expect(validateDay([]), isNull);
    expect(validateDay([period(1, 13, 17), period(1, 9, 13)]), isNull);
    expect(validateDay([period(1, 12, 17), period(1, 9, 13)]), isNotNull);
    expect(validateDay([period(1, 9, 17), period(1, 10, 11)]), isNotNull);
    expect(validateDay([period(1, 9, 9)]), isNotNull);
    expect(validateDay([period(1, 22, 6)]), isNotNull);
    final six = [for (var i = 0; i < 6; i++) period(1, i, i + 1)];
    expect(validateDay(six), isNull);
    expect(validateDay([...six, period(1, 8, 9)]), isNotNull);
  });

  test('a new period follows the last one', () {
    final week = <WorkPeriod>[].withNewPeriod(1);
    expect(week, [period(1, 9, 17)]);
    expect(week.withNewPeriod(1).last, period(1, 17, 18));
  });

  test('copying a day replaces only the chosen days', () {
    final week = [period(1, 9, 12), period(1, 13, 17), period(2, 8, 9)];
    expect(sortPeriods([...week, period(3, 1, 2)].copyingDay(1, {2})), [
      ...week.take(2),
      period(2, 9, 12),
      period(2, 13, 17),
      period(3, 1, 2),
    ]);
  });

  test('working hours are HH:MM', () {
    final json = {'weekday': 0, 'startTime': '09:05', 'endTime': '23:59'};
    expect(WorkPeriod.fromJson(json).toJson(), json);
    for (final time in ['24:00', '9:00', '09:60', '09:00:00']) {
      expect(
        () => WorkPeriod.fromJson({...json, 'startTime': time}),
        throwsFormatException,
      );
    }
  });

  test('dates never move', () {
    final date = PlainDate.parse('2027-03-28');
    expect('$date', '2027-03-28');
    expect('${PlainDate.fromDateTime(date.toDateTime())}', '2027-03-28');
    expect('${date.addDays(4)}', '2027-04-01');
    expect(date.label, 'Sun 28 Mar 2027');
    expect(date.daysThrough(date), 1);
    // Across the clock changes in spring and autumn.
    expect(date.daysThrough(PlainDate.parse('2028-03-27')), 366);
    for (final text in ['2027-02-29', '2027-13-01', '27-1-1', '']) {
      expect(() => PlainDate.parse(text), throwsFormatException);
    }
  });

  test('days off are at most 366 days, in order', () {
    final start = PlainDate.parse('2027-01-10');
    expect(validateDaysOff(null, start), isNotNull);
    expect(validateDaysOff(start, start), isNull);
    expect(validateDaysOff(start, start.addDays(-1)), isNotNull);
    expect(validateDaysOff(start, start.addDays(365)), isNull);
    expect(validateDaysOff(start, start.addDays(366)), isNotNull);
  });

  test('time zones are found by old and new names', () {
    const zones = [
      'America/New_York',
      'Asia/Calcutta',
      'Asia/Karachi',
      'Asia/Katmandu',
      'Asia/Rangoon',
      'Asia/Saigon',
      'Europe/Kiev',
    ];
    for (final (query, zone, shown) in [
      ('kolkata', 'Asia/Calcutta', 'Asia/Kolkata'),
      ('CALCUTTA', 'Asia/Calcutta', 'Asia/Kolkata'),
      ('Kyiv', 'Europe/Kiev', 'Europe/Kyiv'),
      ('ho chi minh', 'Asia/Saigon', 'Asia/Ho Chi Minh'),
      ('ho_chi', 'Asia/Saigon', 'Asia/Ho Chi Minh'),
      ('yangon', 'Asia/Rangoon', 'Asia/Yangon'),
      ('kathmandu', 'Asia/Katmandu', 'Asia/Kathmandu'),
      ('new york', 'America/New_York', 'America/New York'),
      ('america/new_york', 'America/New_York', 'America/New York'),
    ]) {
      expect(searchTimezones(zones, query), [zone], reason: query);
      expect(displayTimezone(zone), shown);
    }
    expect(searchTimezones(zones, ''), hasLength(zones.length));
    expect(searchTimezones(zones, 'atlantis'), isEmpty);
  });

  test('models refuse data that does not match the API', () {
    final json = {'id': '1', 'name': 'a', 'durationMin': 30, 'priceCents': 5};
    expect(Service.fromJson(json).priceCents, 5);
    expect(
      () => Service.fromJson({...json, 'priceCents': 4.5}),
      throwsFormatException,
    );
    expect(() => Service.fromJson(null), throwsFormatException);
  });
}
