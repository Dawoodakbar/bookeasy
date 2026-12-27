import 'package:material_ui/material_ui.dart';

import '../../models/appointment.dart';
import '../../widgets/page_widgets.dart';

/// Why the customer cannot change an appointment, and what to do instead.
class CannotChangeCard extends StatelessWidget {
  const CannotChangeCard(this.appointment, {super.key, required this.now});

  final Appointment appointment;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final Appointment(:status, :startsAt, :practice) = appointment;
    final (title, reason) = switch (status) {
      AppointmentStatus.cancelled => (
        'This appointment is cancelled',
        'If you still want to come, please book a new time.',
      ),
      AppointmentStatus.completed => (
        'This appointment is over',
        'It cannot be changed any more.',
      ),
      AppointmentStatus.noShow => (
        'This appointment was missed',
        'The practice noted that you did not come, so it cannot be changed.',
      ),
      AppointmentStatus.booked when startsAt.isAfter(now) => (
        'It cannot be changed in the app',
        'It starts in less than 24 hours, so you cannot change or cancel it '
            'here.',
      ),
      AppointmentStatus.booked => (
        'It cannot be changed any more',
        'It has already started, or it is over.',
      ),
    };
    return HintCard(
      icon: Icons.info_outline,
      title: title,
      message:
          '$reason For anything else, contact the practice: '
          '${practice.name}, ${practice.address}',
    );
  }
}
