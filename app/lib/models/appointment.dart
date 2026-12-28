import 'local_time.dart';
import 'plain_date.dart';

enum AppointmentStatus {
  booked('booked'),
  completed('completed'),
  noShow('no_show'),
  cancelled('cancelled');

  const AppointmentStatus(this.wireName);
  final String wireName;

  /// Throws a [FormatException] for a status that is not in docs/api.md.
  static AppointmentStatus parse(String wireName) => values.firstWhere(
    (status) => status.wireName == wireName,
    orElse: () => throw const FormatException('Invalid status'),
  );
}

/// The service or staff member of an appointment.
class Named {
  const Named({required this.id, required this.name});

  /// Throws a [FormatException] when the data does not match docs/api.md.
  factory Named.fromJson(Map<String, dynamic> json) => switch (json) {
    {'id': final String id, 'name': final String name} => Named(
      id: id,
      name: name,
    ),
    _ => throw const FormatException('Invalid name'),
  };

  final String id;
  final String name;
}

/// Where an appointment is.
class AppointmentPractice extends Named {
  const AppointmentPractice({
    required super.id,
    required super.name,
    required this.address,
    required this.timezone,
  });

  factory AppointmentPractice._fromJson(Map<String, dynamic> json) =>
      switch (json) {
        {
          'id': final String id,
          'name': final String name,
          'address': final String address,
          'timezone': final String timezone,
        } =>
          AppointmentPractice(
            id: id,
            name: name,
            address: address,
            timezone: timezone,
          ),
        _ => throw const FormatException('Invalid practice'),
      };

  final String address;
  final String timezone;
}

/// What customers and owners both see of an appointment.
abstract class BookedTime {
  const BookedTime({
    required this.id,
    required this.status,
    required this.startsAt,
    required this.endsAt,
    required this.date,
    required this.startTime,
    required this.durationMin,
    required this.priceCents,
    required this.currency,
    required this.service,
    required this.staff,
  });

  final String id;
  final AppointmentStatus status;

  /// The exact moments, in UTC. Only for comparing, and never shown.
  final DateTime startsAt;
  final DateTime endsAt;

  /// The day, and the minutes after midnight, on the practice's clock.
  final PlainDate date;
  final int startTime;

  /// The length and price as they were when it was booked.
  final int durationMin;
  final int priceCents;
  final String currency;

  final Named service;
  final Named staff;

  String get timezone;
}

/// One appointment of the customer.
class Appointment extends BookedTime {
  const Appointment({
    required super.id,
    required super.status,
    required super.startsAt,
    required super.endsAt,
    required super.date,
    required super.startTime,
    required super.durationMin,
    required super.priceCents,
    required super.currency,
    required super.service,
    required super.staff,
    required this.changeUntil,
    required this.changeUntilDate,
    required this.changeUntilTime,
    required this.canChange,
    required this.practice,
  });

  /// Throws a [FormatException] when the data does not match docs/api.md.
  factory Appointment.fromJson(Object? json) => switch (json) {
    {
      'id': final String id,
      'status': final String status,
      'startsAt': final String startsAt,
      'endsAt': final String endsAt,
      'date': final String date,
      'startTime': final String startTime,
      'durationMin': final int durationMin,
      'priceCents': final int priceCents,
      'currency': final String currency,
      'changeUntil': final String changeUntil,
      'changeUntilDate': final String changeUntilDate,
      'changeUntilTime': final String changeUntilTime,
      'canChange': final bool canChange,
      'practice': final Map<String, dynamic> practice,
      'service': final Map<String, dynamic> service,
      'staff': final Map<String, dynamic> staff,
    }
        when [
          startsAt,
          endsAt,
          changeUntil,
        ].every((time) => time.endsWith('Z')) =>
      Appointment(
        id: id,
        status: AppointmentStatus.parse(status),
        startsAt: DateTime.parse(startsAt),
        endsAt: DateTime.parse(endsAt),
        date: PlainDate.parse(date),
        startTime: parseLocalTime(startTime),
        durationMin: durationMin,
        priceCents: priceCents,
        currency: currency,
        changeUntil: DateTime.parse(changeUntil),
        changeUntilDate: PlainDate.parse(changeUntilDate),
        changeUntilTime: parseLocalTime(changeUntilTime),
        canChange: canChange,
        practice: AppointmentPractice._fromJson(practice),
        service: Named.fromJson(service),
        staff: Named.fromJson(staff),
      ),
    _ => throw const FormatException('Invalid appointment'),
  };

  /// Until when the customer can change it: the exact moment, which is never
  /// shown, and the same on the practice's clock.
  final DateTime changeUntil;
  final PlainDate changeUntilDate;
  final int changeUntilTime;

  /// Whether the customer can still move or cancel it.
  final bool canChange;

  final AppointmentPractice practice;

  @override
  String get timezone => practice.timezone;
}
