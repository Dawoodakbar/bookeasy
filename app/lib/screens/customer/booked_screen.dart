import 'package:material_ui/material_ui.dart';

import '../../booking/customer_data.dart';
import '../../models/appointment.dart';
import '../../widgets/app_page.dart';
import '../../widgets/glass.dart';
import '../../widgets/page_widgets.dart';
import 'appointments_screen.dart';
import 'cannot_change_card.dart';
import 'labels.dart';

/// The answer to booking. Back goes to the customer home.
class BookedScreen extends StatelessWidget {
  const BookedScreen({
    super.key,
    required this.customer,
    required this.appointment,
  });

  final CustomerData customer;

  /// As it is now: after a lost answer it may have been changed since.
  final Appointment appointment;

  /// Which reminders the server still sends.
  String? get _reminders {
    if (appointment.status != AppointmentStatus.booked) return null;
    final left = appointment.startsAt.difference(customer.now());
    if (left > const Duration(hours: 2) && !customer.isEmailConfirmed()) {
      return 'We cannot remind you yet. Please confirm your email first: '
          'there is a button on the home page.';
    }
    if (left > const Duration(hours: 24)) {
      return 'We will remind you by email 24 hours and 2 hours before.';
    }
    if (left > const Duration(hours: 2)) {
      return 'We will remind you by email 2 hours before.';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final status = statusLabel(appointment, customer.now());
    return AppPage(
      title: status,
      body: PageBody(
        children: [
          if (appointment.status == AppointmentStatus.booked) ...[
            HintCard(
              announce: true,
              icon: Icons.check_circle_outline,
              title: 'Your appointment is booked',
              message:
                  '${whenLabel(context, appointment)}, '
                  '${cityTime(appointment.practice.timezone)}',
            ),
            const SizedBox(height: 16),
          ],
          if (!appointment.canChange) ...[
            CannotChangeCard(appointment, now: customer.now()),
            const SizedBox(height: 16),
          ],
          DetailsList(appointmentDetails(context, appointment)),
          if (_reminders case final text?) ...[
            const SizedBox(height: 16),
            Text(text),
          ],
          const SizedBox(height: 16),
          MainButton(
            label: 'My appointments',
            onPressed: () => Navigator.pushReplacement(
              context,
              MaterialPageRoute<void>(
                builder: (_) => AppointmentsScreen(customer: customer),
              ),
            ),
          ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }
}
