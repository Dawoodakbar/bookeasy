import 'appointment.dart';
import 'local_time.dart';
import 'plain_date.dart';

/// Who comes: a customer with an account, or a guest added by the owner.
class Person {
  const Person({
    required this.name,
    required this.email,
    required this.phone,
    required this.isGuest,
    required this.getsEmails,
  });

  factory Person._fromJson(Map<String, dynamic> json) => switch (json) {
    {
      'name': final String name,
      'email': final String? email,
      'phone': final String? phone,
      'isGuest': final bool isGuest,
      'getsEmails': final bool getsEmails,
    } =>
      Person(
        name: name,
        email: email,
        phone: phone,
        isGuest: isGuest,
        getsEmails: getsEmails,
      ),
    _ => throw const FormatException('Invalid person'),
  };

  final String name;

  /// Null when it is not known.
  final String? email;
  final String? phone;
  final bool isGuest;

  /// False when BookEasy cannot tell them about changes, so the owner has to.
  final bool getsEmails;
}

/// How telling the customer about the owner's last change by email went.
enum Notice {
  waiting,

  /// The mail server took it, which does not prove that it was read.
  sent,
  failed;

  static Notice? _parse(String? text) => text == null
      ? null
      : values.asNameMap()[text] ??
            (throw const FormatException('Invalid notice'));
}

/// An appointment as the owner of the practice sees it.
class OwnerAppointment extends BookedTime {
  const OwnerAppointment({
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
    required this.endTime,
    required this.timezone,
    required this.hasStarted,
    required this.hasEnded,
    required this.person,
    required this.notice,
  });

  /// Throws a [FormatException] when the data does not match docs/api.md.
  factory OwnerAppointment.fromJson(Object? json) => switch (json) {
    {
      'id': final String id,
      'status': final String status,
      'startsAt': final String startsAt,
      'endsAt': final String endsAt,
      'date': final String date,
      'startTime': final String startTime,
      'endTime': final String endTime,
      'durationMin': final int durationMin,
      'priceCents': final int priceCents,
      'currency': final String currency,
      'timezone': final String timezone,
      'hasStarted': final bool hasStarted,
      'hasEnded': final bool hasEnded,
      'person': final Map<String, dynamic> person,
      'notice': final String? notice,
      'service': final Map<String, dynamic> service,
      'staff': final Map<String, dynamic> staff,
    }
        when startsAt.endsWith('Z') && endsAt.endsWith('Z') =>
      OwnerAppointment(
        id: id,
        status: AppointmentStatus.parse(status),
        startsAt: DateTime.parse(startsAt),
        endsAt: DateTime.parse(endsAt),
        date: PlainDate.parse(date),
        startTime: parseLocalTime(startTime),
        endTime: parseLocalTime(endTime),
        durationMin: durationMin,
        priceCents: priceCents,
        currency: currency,
        timezone: timezone,
        hasStarted: hasStarted,
        hasEnded: hasEnded,
        person: Person._fromJson(person),
        notice: Notice._parse(notice),
        service: Named.fromJson(service),
        staff: Named.fromJson(staff),
      ),
    _ => throw const FormatException('Invalid appointment'),
  };

  /// Minutes after midnight on the practice's clock.
  final int endTime;
  @override
  final String timezone;

  /// Judged by the server, because this device's clock may be wrong.
  final bool hasStarted;
  final bool hasEnded;

  final Person person;

  /// Null when there was nothing to tell.
  final Notice? notice;

  /// Whether the owner still has to say if the person came.
  bool get needsMark => hasEnded && status == AppointmentStatus.booked;
}

/// Monday to Sunday.
class CalendarWeek {
  const CalendarWeek({required this.today, required this.days});

  /// Throws a [FormatException] when the data does not match docs/api.md.
  factory CalendarWeek.fromJson(Object? json) => switch (json) {
    {'today': final String today, 'days': final List<dynamic> days}
        when days.length == 7 =>
      CalendarWeek(
        today: PlainDate.parse(today),
        days: Map.fromEntries(days.map(_day)),
      ),
    _ => throw const FormatException('Invalid week'),
  };

  static MapEntry<PlainDate, List<OwnerAppointment>> _day(Object? json) =>
      switch (json) {
        {
          'date': final String date,
          'appointments': final List<dynamic> appointments,
        } =>
          MapEntry(PlainDate.parse(date), [
            for (final item in appointments) OwnerAppointment.fromJson(item),
          ]),
        _ => throw const FormatException('Invalid day'),
      };

  /// Today at the practice.
  final PlainDate today;

  /// In order, with everything that starts on that day.
  final Map<PlainDate, List<OwnerAppointment>> days;
}
