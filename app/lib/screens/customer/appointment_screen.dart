import 'package:material_ui/material_ui.dart';

import '../../booking/appointment_controllers.dart';
import '../../booking/customer_data.dart';
import '../../error_messages.dart';
import '../../models/appointment.dart';
import '../../widgets/app_page.dart';
import '../../widgets/dialogs.dart';
import '../../widgets/glass.dart';
import '../../widgets/load_view.dart';
import '../../widgets/page_widgets.dart';
import '../../widgets/refresh_on_return.dart';
import 'cannot_change_card.dart';
import 'labels.dart';
import 'reschedule_screen.dart';

/// One appointment, with what can still be done about it.
class AppointmentScreen extends StatefulWidget {
  const AppointmentScreen({
    super.key,
    required this.customer,
    required this.id,
  });

  final CustomerData customer;
  final String id;

  @override
  State<AppointmentScreen> createState() => _AppointmentScreenState();
}

class _AppointmentScreenState extends State<AppointmentScreen>
    with RefreshOnReturn {
  late final _appointment = AppointmentController(
    widget.customer.appointmentsApi,
    widget.id,
  );

  @override
  AppointmentController get shown => _appointment;

  @override
  void initState() {
    super.initState();
    _appointment.load();
  }

  @override
  void dispose() {
    _appointment.dispose();
    super.dispose();
  }

  void _say(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  Future<void> _reschedule(Appointment appointment) async {
    final thisPage = ModalRoute.of(context);
    var moved = false;
    await open<void>(
      RescheduleScreen(
        customer: widget.customer,
        api: widget.customer.appointmentsApi,
        controller: _appointment,
        appointment: appointment,
        backToAppointment: ({bool isMoved = false}) {
          moved = isMoved;
          Navigator.popUntil(context, (route) => route == thisPage);
        },
      ),
    );
    if (moved && mounted) _say('Your appointment was moved.');
  }

  Future<void> _cancel(Appointment appointment) async {
    final cancelled = await confirmRemove(
      context,
      title: 'Cancel this appointment?',
      message:
          '${appointment.service.name}, ${whenLabel(context, appointment)}, at '
          '${appointment.practice.name}. Someone else can then book this time.',
      remove: _appointment.cancel,
      describe: cancelError,
      keepLabel: 'Keep it',
      removeLabel: 'Cancel appointment',
      busyLabel: 'Cancelling...',
    );
    if (cancelled && mounted) _say('Your appointment was cancelled.');
  }

  @override
  Widget build(BuildContext context) => AppPage(
    title: 'Appointment',
    body: LoadView(
      controller: _appointment,
      gone: (error) => HintCard(
        icon: Icons.event_busy,
        title: 'This appointment is not there',
        message: loadError(error).message,
        actionLabel: 'Back',
        onAction: () => Navigator.pop(context),
      ),
      builder: (context, appointment) =>
          PageBody(onRefresh: refresh, children: _content(appointment)),
    ),
  );

  List<Widget> _content(Appointment appointment) {
    final now = widget.customer.now();
    return [
      if (!appointment.canChange) ...[
        CannotChangeCard(appointment, now: now),
        const SizedBox(height: 16),
      ],
      DetailsList([
        ('Status', statusLabel(appointment, now)),
        ...appointmentDetails(context, appointment),
      ]),
      if (appointment.canChange) ...[
        const SizedBox(height: 16),
        MainButton(
          label: 'Reschedule',
          onPressed: () => _reschedule(appointment),
        ),
        const SizedBox(height: 8),
        TextButton(
          style: TextButton.styleFrom(
            foregroundColor: Theme.of(context).colorScheme.error,
          ),
          onPressed: () => _cancel(appointment),
          child: const Text('Cancel appointment'),
        ),
      ],
    ];
  }
}
