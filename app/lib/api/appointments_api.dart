import 'package:flutter/foundation.dart';

import '../models/appointment.dart';
import '../models/plain_date.dart';
import '../models/slot.dart';
import 'api_client.dart';
import 'session_client.dart';

typedef AppointmentList = ({
  List<Appointment> upcoming,
  List<Appointment> past,
  bool hasMorePast,
});

/// What can be done with one appointment, in the same way for customers and for
/// owners. Only the path and what they see are different.
abstract class AppointmentChanges<A extends BookedTime> {
  const AppointmentChanges(this.client);

  @protected
  final SessionClient client;

  @protected
  List<String> get path;

  /// Throws a [FormatException] when the data does not match docs/api.md.
  @protected
  A parse(Object? json);

  @protected
  A one(Map<String, dynamic> json) => parseJson(json['appointment'], parse);

  Future<A> appointment(String id) async =>
      one(await client.get(apiPath([...path, id])));

  /// The times it can move to. Leave out [staffId] for anyone.
  Future<SlotRange> slots(
    String id, {
    required String? staffId,
    required PlainDate? from,
    required int days,
  }) async => parseJson(
    await client.get(
      apiPath(
        [...path, id, 'slots'],
        {
          'staffId': ?staffId,
          if (from != null) 'from': '$from',
          'days': '$days',
        },
      ),
    ),
    SlotRange.fromJson,
  );

  /// [staffId] is null for anyone.
  Future<A> move(
    String id, {
    required String? staffId,
    required DateTime startsAt,
  }) async => one(
    await client.put(apiPath([...path, id]), {
      'staffId': staffId,
      'startsAt': utc(startsAt),
    }),
  );

  Future<A> cancel(String id) async =>
      one(await client.post(apiPath([...path, id, 'cancel']), const {}));

  /// Written as in docs/api.md, without a fraction.
  @protected
  static String utc(DateTime time) =>
      time.toUtc().toIso8601String().replaceFirst('.000Z', 'Z');
}

/// Feature 4 (book, reschedule and cancel) in docs/api.md.
class AppointmentsApi extends AppointmentChanges<Appointment> {
  const AppointmentsApi(super.client);

  @override
  List<String> get path => const ['appointments'];

  @override
  Appointment parse(Object? json) => Appointment.fromJson(json);

  Future<AppointmentList> list() async {
    final json = await client.get(apiPath(['appointments']));
    return (
      upcoming: parseJsonList(json['upcoming'], Appointment.fromJson),
      past: parseJsonList(json['past'], Appointment.fromJson),
      hasMorePast: json['hasMorePast'] == true,
    );
  }

  /// [requestId] stays the same when trying again. [staffId] is null for
  /// anyone. The price, currency and length are what the customer saw.
  Future<Appointment> book({
    required String requestId,
    required String practiceId,
    required String serviceId,
    required String? staffId,
    required DateTime startsAt,
    required int priceCents,
    required String currency,
    required int durationMin,
  }) async => one(
    await client.post(apiPath(['appointments']), {
      'requestId': requestId,
      'practiceId': practiceId,
      'serviceId': serviceId,
      'staffId': staffId,
      'startsAt': AppointmentChanges.utc(startsAt),
      'priceCents': priceCents,
      'currency': currency,
      'durationMin': durationMin,
    }),
  );
}
