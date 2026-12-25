import 'dart:convert';

import 'package:http/http.dart' as http;

import 'fake_backend.dart';

typedef Json = Map<String, Object?>;

/// One owner's practice, following Feature 2 of docs/api.md.
class FakeBusiness {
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

  void setUp({String name = 'Bright Dental', String currency = 'PKR'}) =>
      details = {
        'id': _id(),
        'name': name,
        'address': '1 Main Road',
        'timezone': 'Asia/Karachi',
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

  static final _notFound = FakeBackend.error(404, 'NOT_FOUND');
  static final _noContent = http.Response('', 204);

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
      details = {'id': _id(), ...body};
      return FakeBackend.json(201, {'business': details!});
    }
    if (details == null) return _notFound;

    switch ((method, path)) {
      case ('GET', ['business']):
        return FakeBackend.json(200, {'business': details!});
      case ('PUT', ['business']):
        details = {'id': details!['id'], ...body};
        return FakeBackend.json(200, {'business': details!});
      case ('DELETE', ['business', 'services', final id])
          when _has(services, id):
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
        return _items(method, rest, body, list, 'timeOff', 'daysOff');
      case (_, ['business', 'staff', ...final rest]) when rest.length < 2:
        final ids = body['serviceIds'] as List? ?? const [];
        if (!ids.every((id) => _has(services, id as String))) {
          return FakeBackend.error(
            400,
            'INVALID_INPUT',
            message: 'A service does not exist',
          );
        }
        return _items(method, rest, body, staff, 'staff', 'staffMember');
    }
    return _notFound;
  }

  static bool _has(List<Json> items, String id) =>
      items.any((item) => item['id'] == id);

  http.Response _items(
    String method,
    List<String> path,
    Json body,
    List<Json> items,
    String listKey,
    String itemKey,
  ) {
    if (path.isEmpty) {
      if (method == 'GET') return FakeBackend.json(200, {listKey: items});
      final item = {'id': _id(), ...body};
      items.add(item);
      return FakeBackend.json(201, {itemKey: item});
    }
    final index = items.indexWhere((item) => item['id'] == path.single);
    if (index < 0) return _notFound;
    if (method == 'DELETE') {
      items.removeAt(index);
      return _noContent;
    }
    items[index] = {'id': path.single, ...body};
    return FakeBackend.json(200, {itemKey: items[index]});
  }
}
