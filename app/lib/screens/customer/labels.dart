import 'package:material_ui/material_ui.dart';

import '../../browse/slots_controller.dart';
import '../../business/money.dart';
import '../../business/timezones.dart';
import '../../models/appointment.dart';
import '../../widgets/time_format.dart';

const anyoneLabel = 'Anyone available';

/// The time as shown, and which one it is when the clocks go back.
String slotLabel(BuildContext context, ShownSlot shown) {
  final time = formatMinutes(context, shown.slot.startTime);
  return switch (shown.repeat) {
    0 => time,
    1 => '$time (first)',
    _ => '$time (second)',
  };
}

/// Such as `Mon 4 Jan 2027, 9:00 AM`, on the practice's clock.
String whenLabel(BuildContext context, Appointment appointment) =>
    '${appointment.date.label}, '
    '${formatMinutes(context, appointment.startTime)}';

String cityTime(String timezone) => '${timezoneCity(timezone)} time';

/// [now] tells whether a booked appointment is over.
String statusLabel(Appointment appointment, DateTime now) =>
    switch (appointment.status) {
      AppointmentStatus.booked when appointment.endsAt.isBefore(now) => 'Over',
      AppointmentStatus.booked => 'Booked',
      AppointmentStatus.completed => 'Completed',
      AppointmentStatus.noShow => 'Missed',
      AppointmentStatus.cancelled => 'Cancelled',
    };

/// The rows about an appointment that every page shows the same way.
List<(String, String)> appointmentDetails(
  BuildContext context,
  Appointment appointment,
) {
  final practice = appointment.practice;
  return [
    ('Practice', '${practice.name}\n${practice.address}'),
    ('Service', appointment.service.name),
    ('With', appointment.staff.name),
    ('Date', appointment.date.label),
    (
      'Time',
      '${formatMinutes(context, appointment.startTime)}, '
          '${cityTime(practice.timezone)}',
    ),
    ('Length', formatDuration(appointment.durationMin)),
    ('Price', formatPrice(appointment.priceCents, appointment.currency)),
    if (appointment.canChange)
      (
        'Can be changed or cancelled until',
        '${appointment.changeUntilDate.label}, '
            '${formatMinutes(context, appointment.changeUntilTime)} '
            '(24 hours before the start)',
      ),
  ];
}
