import '../models/appointment.dart';
import '../models/owner_appointment.dart';
import '../models/plain_date.dart';
import '../models/slot.dart';
import 'api_client.dart';
import 'appointments_api.dart';

/// Someone without an account. [phone] is null when it is not known.
typedef Guest = ({String name, String? phone});

/// Feature 5 (owner calendar) in docs/api.md.
class CalendarApi extends AppointmentChanges<OwnerAppointment> {
  const CalendarApi(super.client);

  @override
  List<String> get path => const ['business', 'appointments'];

  @override
  OwnerAppointment parse(Object? json) => OwnerAppointment.fromJson(json);

  /// The week that [date] is in, or this week when it is null.
  Future<CalendarWeek> week(PlainDate? date) async => parseJson(
    await client.get(apiPath(path, {if (date != null) 'date': '$date'})),
    CalendarWeek.fromJson,
  );

  /// The free times for a new booking. Leave out [staffId] for anyone.
  Future<SlotRange> newSlots({
    required String serviceId,
    required String? staffId,
    required PlainDate? from,
    required int days,
  }) async => parseJson(
    await client.get(
      apiPath(
        ['business', 'slots'],
        {
          'serviceId': serviceId,
          'staffId': ?staffId,
          if (from != null) 'from': '$from',
          'days': '$days',
        },
      ),
    ),
    SlotRange.fromJson,
  );

  /// Works like booking by a customer: see [AppointmentsApi.book].
  Future<OwnerAppointment> book({
    required Guest guest,
    required String requestId,
    required String serviceId,
    required String? staffId,
    required DateTime startsAt,
    required int priceCents,
    required String currency,
    required int durationMin,
  }) async => one(
    await client.post(apiPath(path), {
      'requestId': requestId,
      'serviceId': serviceId,
      'staffId': staffId,
      'startsAt': AppointmentChanges.utc(startsAt),
      'priceCents': priceCents,
      'currency': currency,
      'durationMin': durationMin,
      'guestName': guest.name,
      'guestPhone': guest.phone,
    }),
  );

  /// Completed or no-show, or booked to undo that.
  Future<OwnerAppointment> setStatus(
    String id,
    AppointmentStatus status,
  ) async => one(
    await client.put(apiPath([...path, id, 'status']), {
      'status': status.wireName,
    }),
  );
}
