import 'package:material_ui/material_ui.dart';

import '../../api/api_error_code.dart';
import '../../api/api_exception.dart';
import '../../api/appointments_api.dart';
import '../../booking/appointment_controllers.dart';
import '../../booking/customer_data.dart';
import '../../browse/slots_controller.dart';
import '../../error_messages.dart';
import '../../models/appointment.dart';
import '../../models/plain_date.dart';
import '../../widgets/app_page.dart';
import '../../widgets/page_widgets.dart';
import 'confirm_form.dart';
import 'labels.dart';
import 'times_screen.dart';

typedef BackToAppointment = void Function({bool isMoved});

/// The times an appointment can move to, first with the same staff member.
class RescheduleScreen<A extends BookedTime> extends StatefulWidget {
  const RescheduleScreen({
    super.key,
    required this.customer,
    required this.api,
    required this.controller,
    required this.appointment,
    required this.backToAppointment,
  });

  /// Null for the owner.
  final CustomerData? customer;
  final AppointmentChanges<A> api;
  final AppointmentController<A> controller;
  final A appointment;
  final BackToAppointment backToAppointment;

  @override
  State<RescheduleScreen<A>> createState() => _RescheduleScreenState<A>();
}

class _RescheduleScreenState<A extends BookedTime>
    extends State<RescheduleScreen<A>> {
  bool get _byOwner => widget.customer == null;
  bool _anyone = false;

  Named get _staff => widget.appointment.staff;

  void _switch() => setState(() => _anyone = !_anyone);

  @override
  Widget build(BuildContext context) => TimesScreen(
    // Another person means other times, so everything starts again.
    key: ValueKey(_anyone),
    create: () => MoveSlotsController(
      widget.api,
      widget.appointment.id,
      _anyone ? null : _staff,
    ),
    top: _top,
    gone: _gone,
    confirm: (details, date, shown) => MoveScreen(
      customer: widget.customer,
      controller: widget.controller,
      appointment: details.appointment,
      staff: _anyone ? null : _staff,
      date: date,
      shown: shown,
      backToAppointment: widget.backToAppointment,
    ),
  );

  Widget _top(BuildContext context, MoveDetails details) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        '${_byOwner ? 'The' : 'Your'} time now: ${whenLabel(context, details.appointment)}, with '
        '${details.appointment.staff.name}. It stays booked until you confirm '
        'a new one.',
      ),
      const SizedBox(height: 8),
      OutlinedButton(
        onPressed: _switch,
        child: Text(
          _anyone
              ? 'Show only times with ${_staff.name}'
              : 'Show times with anyone',
        ),
      ),
      const SizedBox(height: 16),
    ],
  );

  Widget _gone(ApiException error) =>
      error.code == ApiErrorCode.staffNotFound && !_anyone
      ? HintCard(
          icon: Icons.event_busy,
          title: '${_staff.name} is not available any more',
          message:
              '${_byOwner ? 'The' : 'Your'} appointment stays booked. You can look for a time with '
              'someone else.',
          actionLabel: 'Show times with anyone',
          onAction: _switch,
        )
      : HintCard(
          icon: Icons.event_busy,
          title: 'It cannot be moved',
          message: moveError(error, byOwner: _byOwner).message,
          actionLabel: NextStep.appointment.label,
          onAction: widget.backToAppointment,
        );
}

/// The old and the new time, and the button that moves the appointment.
class MoveScreen extends StatelessWidget {
  const MoveScreen({
    super.key,
    required this.customer,
    required this.controller,
    required this.appointment,
    required this.staff,
    required this.date,
    required this.shown,
    required this.backToAppointment,
  });

  /// Null for the owner.
  final CustomerData? customer;
  final AppointmentController controller;
  final BookedTime appointment;

  /// Null for anyone.
  final Named? staff;
  final PlainDate date;
  final ShownSlot shown;
  final BackToAppointment backToAppointment;

  String get _who {
    if (staff case final staff?) return staff.name;
    final now = appointment.staff;
    return shown.slot.staffIds.contains(now.id)
        ? '$anyoneLabel (${now.name} if still free)'
        : '$anyoneLabel (${now.name} is not free then)';
  }

  @override
  Widget build(BuildContext context) {
    final city = cityTime(appointment.timezone);
    if (shown.slot.startsAt == appointment.startsAt) {
      return AppPage(
        title: 'Check and move',
        body: PageBody(
          children: [
            HintCard(
              icon: Icons.info_outline,
              title: customer == null
                  ? 'This is the time now'
                  : 'This is your time now',
              message: '${whenLabel(context, appointment)}, $city',
              actionLabel: NextStep.times.label,
              onAction: () => Navigator.pop(context),
            ),
          ],
        ),
      );
    }
    return ConfirmForm(
      customer: customer,
      title: 'Check and move',
      startsAt: shown.slot.startsAt,
      label: 'Move appointment',
      busyLabel: 'Moving...',
      send: () =>
          controller.move(staffId: staff?.id, startsAt: shown.slot.startsAt),
      describe: (error) => moveError(error, byOwner: customer == null),
      onDone: () => backToAppointment(isMoved: true),
      steps: {
        NextStep.times: () => Navigator.pop(context),
        NextStep.appointment: backToAppointment,
      },
      details: [
        DetailsList([
          ('Service', appointment.service.name),
          (
            'Old time',
            '${whenLabel(context, appointment)}, $city\n'
                'With ${appointment.staff.name}',
          ),
          (
            'New time',
            '${date.label}, ${slotLabel(context, shown)}, $city\n'
                'With $_who',
          ),
        ]),
      ],
    );
  }
}
