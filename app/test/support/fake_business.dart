import 'dart:convert';

import 'package:bookeasy/models/plain_date.dart';
import 'package:http/http.dart' as http;

import 'fake_backend.dart';
import 'fake_calendar.dart';
import 'fake_stats.dart';

typedef Json = Map<String, Object?>;

/// One owner's practice, following Features 2 and 3 of docs/api.md.
class FakeBusiness {
  /// False when customers have not confirmed their email.
  bool customersGetEmails = true;

  Json? details;
  final services = <Json>[];
  final staff = <Json>[];
  final hours = <String, List<Object?>>{};
  final daysOff = <String, List<Json>>{};
  List<String> timezones = [
    'America/New_York',
    'Asia/Calcutta',
    'Asia/Karachi',
    'Asia/Katmandu',
    'Asia/Rangoon',
    'Asia/Saigon',
    'Europe/Kiev',
  ];

  var _nextId = 1;
  String _id() => 'id-${_nextId++}';

  /// Set by the server, and never by a request.
  String code = 'ABC234';

  /// Today at the practice.
  PlainDate today = const PlainDate(2027, 1, 4);

  /// The moment it is now, also for the app in tests about appointments.
  DateTime now = DateTime.utc(2027, 1, 3, 20);

  /// Of all customers, in the shape of docs/api.md plus `customer`.
  final appointments = <Json>[];

  bool _isUpcoming(Json appointment) =>
      appointment['status'] == 'booked' &&
      DateTime.parse('${appointment['endsAt']}').isAfter(now);

  bool _hasUpcoming(String kind, String id) => appointments.any(
    (appointment) =>
        _isUpcoming(appointment) && (appointment[kind]! as Json)['id'] == id,
  );

  /// Whether [staffId] has nothing else in the [minutes] after [startsAt].
  bool isFree(Object? staffId, String startsAt, int minutes, {String? except}) {
    final start = DateTime.parse(startsAt);
    final end = start.add(Duration(minutes: minutes));
    return !appointments.any(
      (other) =>
          other['id'] != except &&
          other['status'] != 'cancelled' &&
          (other['staff']! as Json)['id'] == staffId &&
          DateTime.parse('${other['startsAt']}').isBefore(end) &&
          DateTime.parse('${other['endsAt']}').isAfter(start),
    );
  }

  /// Free times by day, as the server would calculate them.
  final slots = <PlainDate, List<Json>>{};

  /// Adds times such as `09:00`. [offset] is the practice's UTC offset.
  void addSlots(
    PlainDate date,
    List<String> times, {
    required List<String> staffIds,
    String offset = '+05:00',
  }) => slots.putIfAbsent(date, () => []).addAll([
    for (final time in times)
      {
        'startsAt': DateTime.parse('${date}T$time:00$offset').toIso8601String(),
        'startTime': time,
        'staffIds': staffIds,
      },
  ]);

  void setUp({
    String name = 'Bright Dental',
    String currency = 'PKR',
    String timezone = 'Asia/Karachi',
  }) => details = {
    'id': _id(),
    'name': name,
    'address': '1 Main Road',
    'timezone': timezone,
    'currency': currency,
  };

  String addService(String name, {int minutes = 30, int cents = 250000}) {
    final id = _id();
    services.add({
      'id': id,
      'name': name,
      'durationMin': minutes,
      'priceCents': cents,
    });
    return id;
  }

  String addStaff(String name, {List<String> serviceIds = const []}) {
    final id = _id();
    staff.add({'id': id, 'name': name, 'serviceIds': serviceIds});
    return id;
  }

  static http.Response _notFound(String what) =>
      FakeBackend.error(404, '${what}_NOT_FOUND');
  static final _noContent = http.Response('', 204);

  /// A practice with one service that Dr. Sara and Dr. Ali offer.
  ({String service, String sara, String ali}) setUpBookable({
    String name = 'Bright Dental',
    String timezone = 'Asia/Karachi',
  }) {
    setUp(name: name, timezone: timezone);
    final service = addService('Cleaning');
    final ali = addStaff('Dr. Ali', serviceIds: [service]);
    final sara = addStaff('Dr. Sara', serviceIds: [service]);
    addHours(ali);
    addHours(sara);
    return (service: service, sara: sara, ali: ali);
  }

  void addHours(String staffId) => hours[staffId] = [
    {'weekday': 1, 'startTime': '09:00', 'endTime': '17:00'},
  ];

  Json get _business => {...details!, 'code': code, 'bookable': bookable};

  bool get bookable => details != null && _publicStaff.isNotEmpty;

  List<Json> get _publicStaff => [
    for (final member in staff)
      if ((hours[member['id']] ?? const []).isNotEmpty &&
          (member['serviceIds']! as List).isNotEmpty)
        member,
  ];

  List<Json> get _publicServices => [
    for (final service in services)
      if (_publicStaff.any(
        (member) => (member['serviceIds']! as List).contains(service['id']),
      ))
        service,
  ];

  Json get summary => {
    for (final key in ['id', 'name', 'address']) key: details![key],
  };

  Json get practice => {
    ...summary,
    'timezone': details!['timezone'],
    'currency': details!['currency'],
    'services': _publicServices,
    'staff': _publicStaff,
  };

  /// [moving] is the appointment to leave out, with its saved length.
  http.Response slotsFor(Map<String, String> query, {Json? moving}) {
    final serviceId = query['serviceId'];
    if (serviceId == null) return FakeBackend.error(400, 'INVALID_INPUT');
    final staffId = query['staffId'];
    final free = [
      for (final member in _publicStaff)
        if ((member['serviceIds']! as List).contains(serviceId) &&
            (staffId == null || staffId == member['id']))
          member['id'],
    ];
    if (free.isEmpty) {
      return _notFound(staffId == null ? 'SERVICE' : 'STAFF');
    }

    final minutes =
        (moving ??
                services.firstWhere(
                  (service) => service['id'] == serviceId,
                ))['durationMin']!
            as int;
    bool isOpen(Object? id, Json slot) => isFree(
      id,
      '${slot['startsAt']}',
      minutes,
      except: moving?['id'] as String?,
    );
    final from = switch (query['from']) {
      final text? => PlainDate.parse(text),
      null => today,
    };
    final days = int.parse(query['days'] ?? '7');
    if (days < 1 || days > 31) return FakeBackend.error(400, 'INVALID_INPUT');
    final lastDate = today.addDays(90);
    return FakeBackend.json(200, {
      'today': '$today',
      'lastDate': '$lastDate',
      'days': [
        for (var i = 0; i < days; i++)
          _day(from.addDays(i), lastDate, free, isOpen),
      ],
    });
  }

  Json _day(
    PlainDate date,
    PlainDate lastDate,
    List<Object?> free,
    bool Function(Object? staffId, Json slot) isOpen,
  ) => {
    'date': '$date',
    'slots': [
      if (!date.isBefore(today) && !lastDate.isBefore(date))
        for (final slot in slots[date] ?? const <Json>[])
          if ([
                for (final id in slot['staffIds']! as List)
                  if (free.contains(id) && isOpen(id, slot)) id,
              ]
              case final ids when ids.isNotEmpty)
            {...slot, 'staffIds': ids},
    ],
  };

  static Json _ownFields(Json body) =>
      {...body}..removeWhere((key, _) => key == 'code' || key == 'bookable');

  http.Response handle(http.Request request) {
    final method = request.method;
    final path = request.url.pathSegments.skip(1).toList();
    final body = request.body.isEmpty
        ? const <String, Object?>{}
        : jsonDecode(request.body) as Json;

    if (path case ['timezones']) {
      return FakeBackend.json(200, {'timezones': timezones});
    }
    if ((method, path) case ('POST', ['business'])) {
      if (details != null) return FakeBackend.error(409, 'BUSINESS_EXISTS');
      details = {'id': _id(), ..._ownFields(body)};
      return FakeBackend.json(201, {'business': _business});
    }
    if (details == null) {
      return FakeBackend.error(404, 'BUSINESS_NOT_SET_UP');
    }

    if (path case ['business', 'stats']) {
      return fakeStats(this, request.url.queryParameters);
    }
    if (path case ['business', 'appointments' || 'slots', ...]) {
      return FakeCalendar(this).handle(method, path.skip(1).toList(), {
        ...body,
        ...request.url.queryParameters,
      });
    }
    switch ((method, path)) {
      case ('GET', ['business']):
        return FakeBackend.json(200, {'business': _business});
      case ('PUT', ['business']):
        details = {'id': details!['id'], ..._ownFields(body)};
        return FakeBackend.json(200, {'business': _business});
      case ('DELETE', ['business', 'services', final id])
          when _has(services, id):
        if (_hasUpcoming('service', id)) {
          return FakeBackend.error(409, 'HAS_APPOINTMENTS');
        }
        services.removeWhere((service) => service['id'] == id);
        for (final member in staff) {
          member['serviceIds'] = [
            for (final other in member['serviceIds']! as List)
              if (other != id) other,
          ];
        }
        return _noContent;
      case (_, ['business', 'services', ...final rest]):
        return _items(method, rest, body, services, 'services', 'service');
      case (_, ['business', 'staff', final id, 'working-hours'])
          when _has(staff, id):
        if (method == 'PUT') hours[id] = body['workingHours']! as List;
        return FakeBackend.json(200, {'workingHours': hours[id] ?? []});
      case (_, ['business', 'staff', final id, 'time-off', ...final rest])
          when _has(staff, id):
        final list = daysOff.putIfAbsent(id, () => []);
        final count = appointments.where((appointment) {
          final date = '${appointment['date']}';
          return _isUpcoming(appointment) &&
              (appointment['staff']! as Json)['id'] == id &&
              date.compareTo('${body['startDate']}') >= 0 &&
              date.compareTo('${body['endDate']}') <= 0;
        }).length;
        return _items(method, rest, body, list, 'timeOff', 'daysOff', {
          'appointmentCount': count,
        });
      case ('DELETE', ['business', 'staff', final id])
          when _hasUpcoming('staff', id):
        return FakeBackend.error(409, 'HAS_APPOINTMENTS');
      case (_, ['business', 'staff', ...final rest]) when rest.length < 2:
        final ids = body['serviceIds'] as List? ?? const [];
        if (!ids.every((id) => _has(services, id as String))) {
          return FakeBackend.error(
            400,
            'INVALID_INPUT',
            message: 'A service does not exist',
            fields: {'serviceIds': 'A service does not exist'},
          );
        }
        return _items(method, rest, body, staff, 'staff', 'staffMember');
      case (_, ['business', 'staff', ...]):
        return _notFound('STAFF');
    }
    return _notFound('PATH');
  }

  static bool _has(List<Json> items, String id) =>
      items.any((item) => item['id'] == id);

  http.Response _items(
    String method,
    List<String> path,
    Json body,
    List<Json> items,
    String listKey,
    String itemKey, [
    Json extra = const {},
  ]) {
    if (path.isEmpty) {
      if (method == 'GET') return FakeBackend.json(200, {listKey: items});
      final limit = {'services': 100, 'staff': 50}[listKey];
      if (limit != null && items.length >= limit) {
        return FakeBackend.error(409, 'LIMIT_REACHED');
      }
      final item = {'id': _id(), ...body};
      items.add(item);
      return FakeBackend.json(201, {itemKey: item, ...extra});
    }
    final index = items.indexWhere((item) => item['id'] == path.single);
    if (index < 0) {
      return _notFound(switch (listKey) {
        'services' => 'SERVICE',
        'staff' => 'STAFF',
        _ => 'TIME_OFF',
      });
    }
    if (method == 'DELETE') {
      items.removeAt(index);
      return _noContent;
    }
    items[index] = {'id': path.single, ...body};
    return FakeBackend.json(200, {itemKey: items[index]});
  }
}
