import 'dart:convert';

import 'package:bookeasy/models/plain_date.dart';
import 'package:http/http.dart' as http;

import 'fake_backend.dart';
import 'fake_business.dart';

/// Feature 4 of docs/api.md, for one customer.
class FakeAppointments {
  FakeAppointments(this.businesses, this.customer);

  final Iterable<FakeBusiness> businesses;
  final String customer;

  static http.Response _error(int status, String code) =>
      FakeBackend.error(status, code);
  static String _id(Object? json) => '${(json! as Json)['id']}';
  static DateTime _start(Json appointment) =>
      DateTime.parse('${appointment['startsAt']}');

  Iterable<(FakeBusiness, Json)> get _mine => [
    for (final business in businesses)
      for (final appointment in business.appointments)
        if (appointment['customer'] == customer) (business, appointment),
  ];

  static bool _canChange(FakeBusiness business, Json appointment) =>
      appointment['status'] == 'booked' &&
      !business.now.isAfter(
        _start(appointment).subtract(const Duration(hours: 24)),
      );

  /// The day before is written on the clock as usual: no clock changes here.
  static Json _public(FakeBusiness business, Json appointment) =>
      {
          ...appointment,
          'changeUntilDate':
              '${PlainDate.parse('${appointment['date']}').addDays(-1)}',
          'changeUntilTime': appointment['startTime'],
          'changeUntil': _start(appointment)
              .subtract(const Duration(hours: 24))
              .toIso8601String()
              .replaceFirst('.000Z', 'Z'),
          'canChange': _canChange(business, appointment),
          'practice': {
            ...business.summary,
            'timezone': business.details!['timezone'],
          },
        }
        ..remove('customer')
        ..remove('requestId');

  static http.Response _answer(
    FakeBusiness business,
    Json appointment, [
    int status = 200,
  ]) =>
      FakeBackend.json(status, {'appointment': _public(business, appointment)});

  http.Response handle(http.Request request) {
    final body = request.body.isEmpty
        ? const <String, Object?>{}
        : jsonDecode(request.body) as Json;
    final path = request.url.pathSegments.skip(2).toList();
    if (path.isEmpty) return request.method == 'GET' ? _list() : _book(body);

    final found = _mine
        .where((entry) => entry.$2['id'] == path.first)
        .firstOrNull;
    if (found == null) return _error(404, 'APPOINTMENT_NOT_FOUND');
    final (business, appointment) = found;
    final status = appointment['status'];
    final refused = status != 'booked'
        ? _error(409, 'APPOINTMENT_CLOSED')
        : _canChange(business, appointment)
        ? null
        : _error(409, 'TOO_LATE');

    switch ((request.method, path.skip(1).toList())) {
      case ('GET', []):
        return _answer(business, appointment);
      case ('GET', ['slots']):
        return refused ??
            business.slotsFor({
              ...request.url.queryParameters,
              'serviceId': _id(appointment['service']),
            }, moving: appointment);
      case ('POST', ['cancel']):
        if (status == 'cancelled') return _answer(business, appointment);
        if (refused != null) return refused;
        appointment['status'] = 'cancelled';
        return _answer(business, appointment);
      case ('PUT', []):
        final staffId = body['staffId'] as String?;
        final current = _id(appointment['staff']);
        if (status == 'booked' &&
            _start(appointment) == DateTime.parse('${body['startsAt']}') &&
            (staffId ?? current) == current) {
          return _answer(business, appointment);
        }
        if (refused != null) return refused;
        final place = _place(
          business,
          '${body['startsAt']}',
          staffId,
          appointment['durationMin']! as int,
          prefers: current,
          except: '${appointment['id']}',
        );
        if (place == null) return _error(409, 'SLOT_TAKEN');
        appointment.addAll(place);
        return _answer(business, appointment);
    }
    return _error(404, 'PATH_NOT_FOUND');
  }

  http.Response _list() {
    final all = [..._mine]
      ..sort((a, b) => _start(a.$2).compareTo(_start(b.$2)));
    bool isUpcoming((FakeBusiness, Json) entry) =>
        entry.$2['status'] == 'booked' &&
        DateTime.parse('${entry.$2['endsAt']}').isAfter(entry.$1.now);
    final past = all.reversed.where((entry) => !isUpcoming(entry));
    return FakeBackend.json(200, {
      'upcoming': [
        for (final (business, item) in all.where(isUpcoming))
          _public(business, item),
      ],
      'past': [
        for (final (business, item) in past.take(50)) _public(business, item),
      ],
      'hasMorePast': past.length > 50,
    });
  }

  http.Response _book(Json body) {
    for (final (business, appointment) in _mine) {
      if (appointment['requestId'] == body['requestId']) {
        return _answer(business, appointment);
      }
    }
    final business = businesses
        .where(
          (item) => item.bookable && _id(item.details) == body['practiceId'],
        )
        .firstOrNull;
    if (business == null) return _error(404, 'PRACTICE_NOT_FOUND');
    final service = (business.practice['services']! as List)
        .cast<Json>()
        .where((item) => item['id'] == body['serviceId'])
        .firstOrNull;
    if (service == null) return _error(404, 'SERVICE_NOT_FOUND');
    final staffId = body['staffId'] as String?;
    if (staffId != null &&
        !(business.practice['staff']! as List).any(
          (item) => _id(item) == staffId,
        )) {
      return _error(404, 'STAFF_NOT_FOUND');
    }
    if (service['priceCents'] != body['priceCents'] ||
        business.details!['currency'] != body['currency'] ||
        service['durationMin'] != body['durationMin']) {
      return _error(409, 'SERVICE_CHANGED');
    }
    final upcoming = jsonDecode(_list().body) as Json;
    if ((upcoming['upcoming']! as List).length >= 10) {
      return _error(409, 'LIMIT_REACHED');
    }
    final minutes = service['durationMin']! as int;
    final place = _place(business, '${body['startsAt']}', staffId, minutes);
    if (place == null) return _error(409, 'SLOT_TAKEN');
    final appointment = <String, Object?>{
      'id': 'appointment-${business.appointments.length + 1}',
      'requestId': body['requestId'],
      'customer': customer,
      'status': 'booked',
      ...place,
      'durationMin': minutes,
      'priceCents': service['priceCents'],
      'currency': business.details!['currency'],
      'service': {'id': service['id'], 'name': service['name']},
    };
    business.appointments.add(appointment);
    return _answer(business, appointment, 201);
  }

  /// The time and staff member, or null when that is not free.
  static Json? _place(
    FakeBusiness business,
    String startsAt,
    String? staffId,
    int minutes, {
    String? prefers,
    String? except,
  }) {
    final start = DateTime.parse(startsAt);
    for (final MapEntry(key: date, value: slots) in business.slots.entries) {
      for (final slot in slots) {
        if (DateTime.parse('${slot['startsAt']}') != start) continue;
        final free = [
          for (final id in slot['staffIds']! as List)
            if ((staffId == null || staffId == id) &&
                business.isFree(id, startsAt, minutes, except: except))
              id,
        ];
        if (free.isEmpty) continue;
        final id = free.contains(prefers) ? prefers : free.first;
        final member = business.staff.firstWhere((item) => item['id'] == id);
        String utc(DateTime time) =>
            time.toIso8601String().replaceFirst('.000Z', 'Z');
        return {
          'startsAt': utc(start),
          'endsAt': utc(start.add(Duration(minutes: minutes))),
          'date': '$date',
          'startTime': slot['startTime'],
          'staff': {'id': id, 'name': member['name']},
        };
      }
    }
    return null;
  }
}
