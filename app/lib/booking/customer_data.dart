import '../api/appointments_api.dart';
import '../api/calendar_api.dart';
import '../api/practices_api.dart';
import '../api/session_client.dart';
import '../logic/uuid.dart';
import '../models/appointment.dart';

/// Everything the customer pages need for one login. It is thrown away when
/// the session ends, so nothing carries over to the next user.
class CustomerData {
  CustomerData(
    SessionClient client, {
    required this.isEmailConfirmed,
    this.now = DateTime.now,
  }) : practicesApi = PracticesApi(client),
       appointmentsApi = AppointmentsApi(client);

  final PracticesApi practicesApi;
  final AppointmentsApi appointmentsApi;
  final attempts = BookingAttempts();

  /// Without this the customer gets no reminders.
  final bool Function() isEmailConfirmed;

  /// Only for comparing with exact moments, never for showing a time.
  final DateTime Function() now;

  /// Whether the customer can no longer change something that starts then.
  bool isTooLateToChange(DateTime startsAt) =>
      startsAt.difference(now()) < const Duration(hours: 24);
}

/// What to book. [staffId] is null for anyone, and [guest] is null when
/// customers book for themselves.
typedef BookingChoice = ({
  String practiceId,
  String serviceId,
  String? staffId,
  DateTime startsAt,
  Guest? guest,
});

/// Remembers the request ID of every choice that was not booked for certain, so
/// that choosing the same again after a lost answer never books twice.
class BookingAttempts {
  final _ids = <BookingChoice, String>{};

  String idFor(BookingChoice choice) => _ids.putIfAbsent(choice, newUuid);

  /// The same choice is a new booking from now on, such as for another child.
  void finish(BookingChoice choice) => _ids.remove(choice);

  /// Also for choices that the customer can now see in their list.
  void finishListed(List<Appointment> appointments) => _ids.removeWhere(
    (choice, _) => appointments.any(
      (appointment) =>
          appointment.practice.id == choice.practiceId &&
          appointment.service.id == choice.serviceId &&
          (choice.staffId ?? appointment.staff.id) == appointment.staff.id &&
          appointment.startsAt == choice.startsAt,
    ),
  );
}
