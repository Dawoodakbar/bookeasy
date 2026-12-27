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

/// Feature 4 (book, reschedule and cancel) in docs/api.md.
class AppointmentsApi {
  const AppointmentsApi(this._client);

  final SessionClient _client;

  Future<AppointmentList> list() async {
    final json = await _client.get(apiPath(['appointments']));
    return (
      upcoming: parseJsonList(json['upcoming'], Appointment.fromJson),
      past: parseJsonList(json['past'], Appointment.fromJson),
      hasMorePast: json['hasMorePast'] == true,
    );
  }

  Future<Appointment> appointment(String id) async =>
      _appointment(await _client.get(apiPath(['appointments', id])));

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
  }) async => _appointment(
    await _client.post(apiPath(['appointments']), {
      'requestId': requestId,
      'practiceId': practiceId,
      'serviceId': serviceId,
      'staffId': staffId,
      'startsAt': _utc(startsAt),
      'priceCents': priceCents,
      'currency': currency,
      'durationMin': durationMin,
    }),
  );

  /// The times it can move to. Leave out [staffId] for anyone.
  Future<SlotRange> slots(
    String id, {
    required String? staffId,
    required PlainDate? from,
    required int days,
  }) async => parseJson(
    await _client.get(
      apiPath(
        ['appointments', id, 'slots'],
        {
          'staffId': ?staffId,
          if (from != null) 'from': '$from',
          'days': '$days',
        },
      ),
    ),
    SlotRange.fromJson,
  );

  Future<Appointment> move(
    String id, {
    required String? staffId,
    required DateTime startsAt,
  }) async => _appointment(
    await _client.put(apiPath(['appointments', id]), {
      'staffId': staffId,
      'startsAt': _utc(startsAt),
    }),
  );

  Future<Appointment> cancel(String id) async => _appointment(
    await _client.post(apiPath(['appointments', id, 'cancel']), const {}),
  );

  static Appointment _appointment(Map<String, dynamic> json) =>
      parseJson(json['appointment'], Appointment.fromJson);

  /// Written as in docs/api.md, without a fraction.
  static String _utc(DateTime time) =>
      time.toUtc().toIso8601String().replaceFirst('.000Z', 'Z');
}
