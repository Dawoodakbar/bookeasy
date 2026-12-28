import 'package:bookeasy/models/local_time.dart';
import 'package:bookeasy/models/plain_date.dart';
import 'package:http/http.dart' as http;

import 'fake_appointments.dart';
import 'fake_backend.dart';
import 'fake_business.dart';

/// Feature 5 of docs/api.md, for one practice.
class FakeCalendar {
  FakeCalendar(this.business);

  final FakeBusiness business;

  static http.Response _error(int status, String code) =>
      FakeBackend.error(status, code);
  static String _id(Object? json) => '${(json! as Json)['id']}';
  bool _isPast(Object? time) => !DateTime.parse('$time').isAfter(business.now);

  Json _public(Json appointment) {
    final guest = appointment['guest'] as Json?;
    final end =
        parseLocalTime('${appointment['startTime']}') +
        (appointment['durationMin']! as int);
    return {
        ...appointment,
        'endTime': formatLocalTime(end % (24 * 60)),
        'timezone': business.details!['timezone'],
        'hasStarted': _isPast(appointment['startsAt']),
        'hasEnded': _isPast(appointment['endsAt']),
        'person': {
          'name': guest?['name'] ?? 'Sara',
          'email': guest == null ? appointment['customer'] : null,
          'phone': guest?['phone'],
          'isGuest': guest != null,
          'getsEmails': guest == null && business.customersGetEmails,
        },
        'notice': appointment['notice'],
      }
      ..remove('customer')
      ..remove('guest')
      ..remove('requestId');
  }

  /// The owner changed something that a customer has to hear about.
  void _tell(Json appointment) {
    if (appointment['guest'] == null &&
        business.customersGetEmails &&
        !_isPast(appointment['startsAt'])) {
      appointment['notice'] = 'waiting';
    }
  }

  http.Response _answer(Json appointment, [int status = 200]) =>
      FakeBackend.json(status, {'appointment': _public(appointment)});

  http.Response handle(String method, List<String> path, Json input) {
    if (path case ['slots']) {
      return business.slotsFor(input.cast<String, String>());
    }
    if (path.length == 1) {
      return method == 'GET'
          ? _week('${input['date'] ?? business.today}')
          : _book(input);
    }
    final appointment = business.appointments
        .where((item) => item['id'] == path[1])
        .firstOrNull;
    if (appointment == null) return _error(404, 'APPOINTMENT_NOT_FOUND');
    final status = appointment['status'];
    final closed = _error(409, 'APPOINTMENT_CLOSED');

    switch ((method, path.skip(2).toList())) {
      case ('GET', []):
        return _answer(appointment);
      case ('GET', ['slots']):
        return status != 'booked'
            ? closed
            : business.slotsFor({
                ...input.cast<String, String>(),
                'serviceId': _id(appointment['service']),
              }, moving: appointment);
      case ('POST', ['cancel']):
        if (status != 'booked' && status != 'cancelled') return closed;
        if (status == 'booked') _tell(appointment);
        appointment['status'] = 'cancelled';
        return _answer(appointment);
      case ('PUT', ['status']):
        if (status == 'cancelled') return closed;
        if (!_isPast(appointment['startsAt'])) return _error(409, 'TOO_EARLY');
        appointment['status'] = input['status'];
        return _answer(appointment);
      case ('PUT', []):
        if (status != 'booked') return closed;
        final free = FakeAppointments.place(
          business,
          '${input['startsAt']}',
          input['staffId'] as String?,
          appointment['durationMin']! as int,
          prefers: _id(appointment['staff']),
          except: '${appointment['id']}',
        );
        if (free == null) return _error(409, 'SLOT_TAKEN');
        appointment.addAll(free);
        _tell(appointment);
        return _answer(appointment);
    }
    return _error(404, 'PATH_NOT_FOUND');
  }

  http.Response _week(String date) {
    final monday = PlainDate.parse(date).monday;
    final all = [...business.appointments]
      ..sort((a, b) => '${a['startsAt']}'.compareTo('${b['startsAt']}'));
    return FakeBackend.json(200, {
      'today': '${business.today}',
      'days': [
        for (var i = 0; i < 7; i++)
          {
            'date': '${monday.addDays(i)}',
            'appointments': [
              for (final item in all)
                if (item['date'] == '${monday.addDays(i)}') _public(item),
            ],
          },
      ],
    });
  }

  http.Response _book(Json body) {
    for (final item in business.appointments) {
      if (item['requestId'] == body['requestId']) return _answer(item);
    }
    final service = business.services
        .where((item) => item['id'] == body['serviceId'])
        .firstOrNull;
    if (service == null) return _error(404, 'SERVICE_NOT_FOUND');
    if (service['priceCents'] != body['priceCents'] ||
        service['durationMin'] != body['durationMin'] ||
        business.details!['currency'] != body['currency']) {
      return _error(409, 'SERVICE_CHANGED');
    }
    final minutes = service['durationMin']! as int;
    final free = FakeAppointments.place(
      business,
      '${body['startsAt']}',
      body['staffId'] as String?,
      minutes,
    );
    if (free == null) return _error(409, 'SLOT_TAKEN');
    final appointment = <String, Object?>{
      'id': 'guest-${business.appointments.length + 1}',
      'requestId': body['requestId'],
      'guest': {'name': body['guestName'], 'phone': body['guestPhone']},
      'status': 'booked',
      ...free,
      'durationMin': minutes,
      'priceCents': service['priceCents'],
      'currency': business.details!['currency'],
      'service': {'id': service['id'], 'name': service['name']},
    };
    business.appointments.add(appointment);
    return _answer(appointment, 201);
  }
}
