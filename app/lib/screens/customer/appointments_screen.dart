import 'package:material_ui/material_ui.dart';

import '../../api/appointments_api.dart';
import '../../booking/appointment_controllers.dart';
import '../../booking/customer_data.dart';
import '../../models/appointment.dart';
import '../../widgets/app_page.dart';
import '../../widgets/load_view.dart';
import '../../widgets/page_widgets.dart';
import '../../widgets/refresh_on_return.dart';
import 'appointment_screen.dart';
import 'labels.dart';

/// The customer's upcoming and past appointments.
class AppointmentsScreen extends StatefulWidget {
  const AppointmentsScreen({super.key, required this.customer});

  final CustomerData customer;

  @override
  State<AppointmentsScreen> createState() => _AppointmentsScreenState();
}

class _AppointmentsScreenState extends State<AppointmentsScreen>
    with RefreshOnReturn {
  late final _list = AppointmentsController(widget.customer);

  @override
  AppointmentsController get shown => _list;

  @override
  void initState() {
    super.initState();
    _list.load();
  }

  @override
  void dispose() {
    _list.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AppPage(
    title: 'My appointments',
    body: LoadView(
      controller: _list,
      builder: (context, list) =>
          PageBody(onRefresh: refresh, children: _sections(list)),
    ),
  );

  List<Widget> _sections(AppointmentList list) {
    final (:upcoming, :past, :hasMorePast) = list;
    return [
      const SectionHeader('Upcoming'),
      if (upcoming.isEmpty)
        HintCard(
          icon: Icons.event_available_outlined,
          title: past.isEmpty
              ? 'No appointments yet'
              : 'No upcoming appointments',
          message: 'Appointments you book will be here.',
          actionLabel: 'Find a dentist',
          onAction: () => Navigator.popUntil(context, (route) => route.isFirst),
        ),
      for (final appointment in upcoming) _card(appointment),
      if (past.isNotEmpty) ...[
        const SizedBox(height: 24),
        const SectionHeader('Past and cancelled'),
        for (final appointment in past) _card(appointment),
        if (hasMorePast) Text('Only the last ${past.length} are shown.'),
      ],
    ];
  }

  Widget _card(Appointment appointment) => Card.outlined(
    margin: const EdgeInsets.only(bottom: 8),
    clipBehavior: Clip.antiAlias,
    child: ListTile(
      title: Text(whenLabel(context, appointment)),
      subtitle: Text(
        '${appointment.service.name} with ${appointment.staff.name}\n'
        '${appointment.practice.name}, '
        '${cityTime(appointment.practice.timezone)}\n'
        '${statusLabel(appointment, widget.customer.now())}',
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => open<void>(
        AppointmentScreen(customer: widget.customer, id: appointment.id),
      ),
    ),
  );
}
