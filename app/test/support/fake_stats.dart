import 'package:bookeasy/models/plain_date.dart';
import 'package:http/http.dart' as http;

import 'fake_backend.dart';
import 'fake_business.dart';

/// Feature 6 of docs/api.md, for one practice.
http.Response fakeStats(FakeBusiness business, Map<String, String> query) {
  final to = PlainDate.parse(query['to'] ?? '${business.today}');
  final from = switch (query['from']) {
    final text? => PlainDate.parse(text),
    null => to.addDays(1 - int.parse(query['days'] ?? '28')),
  };
  final all = business.appointments.where((item) {
    final date = PlainDate.parse('${item['date']}');
    return !date.isBefore(from) && !to.isBefore(date);
  }).toList();
  bool isOver(Json item) =>
      !DateTime.parse('${item['endsAt']}').isAfter(business.now);
  int count(bool Function(Json item) test) => all.where(test).length;

  final hours = <(int, int), int>{};
  for (final item in all.where((item) => item['status'] != 'cancelled')) {
    final weekday = PlainDate.parse('${item['date']}').toDateTime().weekday % 7;
    final hour = int.parse('${item['startTime']}'.substring(0, 2));
    hours.update((weekday, hour), (n) => n + 1, ifAbsent: () => 1);
  }
  return FakeBackend.json(200, {
    'today': '${business.today}',
    'from': '$from',
    'to': '$to',
    'bookings': {
      'total': count((item) => item['status'] != 'cancelled'),
      'completed': count((item) => item['status'] == 'completed'),
      'noShow': count((item) => item['status'] == 'no_show'),
      'notMarked': count((item) => item['status'] == 'booked' && isOver(item)),
      'upcoming': count((item) => item['status'] == 'booked' && !isOver(item)),
      'cancelled': count((item) => item['status'] == 'cancelled'),
    },
    'firstNotMarked': ([
      for (final item in all)
        if (item['status'] == 'booked' && isOver(item)) '${item['date']}',
    ]..sort()).firstOrNull,
    'hours': [
      for (final MapEntry(key: (weekday, hour), value: count) in hours.entries)
        {'weekday': weekday, 'hour': hour, 'count': count},
    ],
  });
}
