import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../api/api_exception.dart';
import '../../api/calendar_api.dart';
import '../../business/calendar_controllers.dart';
import '../../business/money.dart';
import '../../error_messages.dart';
import '../../logic/unexpected_errors.dart';
import '../../models/appointment.dart';
import '../../models/owner_appointment.dart';
import '../../widgets/app_page.dart';
import '../../widgets/dialogs.dart';
import '../../widgets/error_view.dart';
import '../../widgets/glass.dart';
import '../../widgets/load_view.dart';
import '../../widgets/page_widgets.dart';
import '../../widgets/refresh_on_return.dart';
import '../../widgets/time_format.dart';
import '../customer/labels.dart';
import '../customer/reschedule_screen.dart';
import 'calendar_labels.dart';

/// One appointment, with everything the owner can do about it.
class OwnerAppointmentScreen extends StatefulWidget {
  const OwnerAppointmentScreen({
    super.key,
    required this.api,
    required this.id,
  });

  final CalendarApi api;
  final String id;

  @override
  State<OwnerAppointmentScreen> createState() => _OwnerAppointmentScreenState();
}

class _OwnerAppointmentScreenState extends State<OwnerAppointmentScreen>
    with RefreshOnReturn {
  late final _appointment = OwnerAppointmentController(widget.api, widget.id);

  /// Notices when it starts or ends, and when the customer changes it.
  late final Timer _timer;

  /// What is being saved now, or null.
  AppointmentStatus? _marking;
  ErrorInfo? _error;

  @override
  OwnerAppointmentController get shown => _appointment;

  @override
  void initState() {
    super.initState();
    _appointment.load();
    _timer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (_marking == null) update();
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    _appointment.dispose();
    super.dispose();
  }

  void _say(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(content: Text(text), duration: const Duration(seconds: 8)),
    );

  Future<void> _mark(AppointmentStatus status) async {
    if (_marking != null) return;
    setState(() {
      _marking = status;
      _error = null;
    });
    ErrorInfo? problem;
    try {
      await _appointment.mark(status);
    } on ApiException catch (error) {
      problem = markError(error);
    } catch (error, stack) {
      logUnexpected(error, stack, during: 'while marking an appointment');
      problem = markError(const ApiException(ApiErrorKind.app));
    }
    if (!mounted) return;
    setState(() {
      _marking = null;
      _error = problem;
    });
    // It was closed in the meantime, so show what it is now.
    if (problem != null) await update();
  }

  Future<void> _reschedule(OwnerAppointment appointment) async {
    setState(() => _error = null);
    final thisPage = ModalRoute.of(context);
    var moved = false;
    await open<void>(
      RescheduleScreen(
        customer: null,
        api: widget.api,
        controller: _appointment,
        appointment: appointment,
        backToAppointment: ({bool isMoved = false}) {
          moved = isMoved;
          Navigator.popUntil(context, (route) => route == thisPage);
        },
      ),
    );
    if (!moved || !mounted) return;
    final person = appointment.person;
    final isEmailed = _appointment.value?.notice != null;
    // Without an email, a customer has nothing to hear: it is back at the
    // time they know, or they are standing at the desk.
    final hint = isEmailed || !person.getsEmails
        ? ' ${tellHint(person, isEmailed: isEmailed)}'
        : '';
    _say('The appointment was moved.$hint');
  }

  Future<void> _cancel(OwnerAppointment appointment) async {
    setState(() => _error = null);
    final person = appointment.person;
    final isEmailed = person.getsEmails && !appointment.hasStarted;
    final cancelled = await confirmRemove(
      context,
      title: 'Cancel this appointment?',
      message:
          '${person.name}, ${appointment.service.name}, '
          '${whenLabel(context, appointment)}. This cannot be undone, and '
          'someone else can then book this time.\n\n'
          '${tellHint(person, isEmailed: isEmailed)}',
      remove: _appointment.cancel,
      describe: (error) => cancelError(error, byOwner: true),
      keepLabel: 'Keep it',
      removeLabel: 'Cancel appointment',
      busyLabel: 'Cancelling...',
    );
    if (cancelled && mounted) _say('The appointment was cancelled.');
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

  List<Widget> _content(OwnerAppointment appointment) {
    final person = appointment.person;
    final isCancelled = appointment.status == AppointmentStatus.cancelled;
    return [
      // Short, so that a phone shows the buttons without scrolling.
      DetailsList([
        ('Status', ownerStatusLabel(appointment)),
        ('Name', person.name),
        if (person.phone case final phone?) ('Phone', phone),
        if (person.email case final email?) ('Email', email),
        (
          'When',
          '${appointment.date.label}, ${fromToLabel(context, appointment)}, '
              '${cityTime(appointment.timezone)}',
        ),
        (
          'Service',
          '${appointment.service.name}, '
              '${formatDuration(appointment.durationMin)}, '
              '${formatPrice(appointment.priceCents, appointment.currency)}',
        ),
        ('With', appointment.staff.name),
        ('Booked by', person.isGuest ? 'You' : 'The customer, in the app'),
        if (appointment.notice case final notice?)
          ('Customer told', noticeLabel(notice)),
      ]),
      const SizedBox(height: 16),
      if (appointment.notice == Notice.failed) ...[
        HintCard(
          icon: Icons.unsubscribe_outlined,
          title: '${person.name} may not know about your change',
          message:
              'The email could not be sent. The address may be wrong. Please '
              'tell them another way if you can.',
        ),
        const SizedBox(height: 16),
      ],
      if (_error case final error?) ...[
        ErrorBanner(error),
        const SizedBox(height: 16),
      ],
      if (appointment.hasStarted && !isCancelled) ..._marks(appointment),
      if (appointment.status == AppointmentStatus.booked) ...[
        OutlinedButton(
          onPressed: _marking != null ? null : () => _reschedule(appointment),
          child: const Text('Reschedule'),
        ),
        const SizedBox(height: 8),
        TextButton(
          style: TextButton.styleFrom(
            foregroundColor: Theme.of(context).colorScheme.error,
          ),
          onPressed: _marking != null ? null : () => _cancel(appointment),
          child: const Text('Cancel appointment'),
        ),
      ],
    ];
  }

  /// Did they come? Every answer can be changed again.
  List<Widget> _marks(OwnerAppointment appointment) {
    Widget button(AppointmentStatus status, String label) {
      final text = _marking == status ? 'Saving...' : label;
      final onPressed = _marking != null ? null : () => _mark(status);
      return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: status == AppointmentStatus.completed
            ? MainButton(label: text, onPressed: onPressed)
            : OutlinedButton(onPressed: onPressed, child: Text(text)),
      );
    }

    final now = appointment.status;
    return [
      SectionHeader(switch (now) {
        AppointmentStatus.booked => 'Did ${appointment.person.name} come?',
        _ => 'Not right?',
      }),
      if (now != AppointmentStatus.completed)
        button(AppointmentStatus.completed, 'Completed'),
      if (now != AppointmentStatus.noShow)
        button(AppointmentStatus.noShow, 'No-show'),
      if (now != AppointmentStatus.booked)
        button(AppointmentStatus.booked, 'Undo'),
    ];
  }
}
