import 'package:material_ui/material_ui.dart';

import '../../models/appointment.dart';
import '../../models/owner_appointment.dart';
import '../../widgets/time_format.dart';

/// What the owner needs to know about an appointment at this moment.
String ownerStatusLabel(OwnerAppointment appointment) =>
    switch (appointment.status) {
      AppointmentStatus.booked when appointment.needsMark =>
        'Over: completed or no-show?',
      AppointmentStatus.booked when appointment.hasStarted => 'Now',
      AppointmentStatus.booked => 'Booked',
      AppointmentStatus.completed => 'Completed',
      AppointmentStatus.noShow => 'No-show',
      AppointmentStatus.cancelled => 'Cancelled',
    };

/// The shape differs too, not only the color.
IconData ownerStatusIcon(OwnerAppointment appointment) =>
    switch (appointment.status) {
      AppointmentStatus.booked when appointment.needsMark => Icons.help_outline,
      AppointmentStatus.booked when appointment.hasStarted =>
        Icons.play_circle_outline,
      AppointmentStatus.booked => Icons.schedule,
      AppointmentStatus.completed => Icons.check_circle_outline,
      AppointmentStatus.noShow => Icons.person_off_outlined,
      AppointmentStatus.cancelled => Icons.cancel_outlined,
    };

/// Such as `9:00 AM to 9:30 AM`.
String fromToLabel(BuildContext context, OwnerAppointment appointment) =>
    '${formatMinutes(context, appointment.startTime)} to '
    '${formatMinutes(context, appointment.endTime)}';

/// BookEasy sends no messages yet, so the owner has to.
String contactHint(Person person) {
  final contact = person.phone ?? person.email;
  return contact == null
      ? 'BookEasy does not send messages yet, and there is no phone number or '
            'email for ${person.name}. Please tell them yourself if you can.'
      : 'BookEasy does not send messages yet, so please tell ${person.name} '
            'yourself: $contact';
}
