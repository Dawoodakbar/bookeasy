import 'package:material_ui/material_ui.dart';

import '../../api/calendar_api.dart';
import '../../booking/booking_controller.dart';
import '../../browse/browse_controllers.dart';
import '../../browse/slots_controller.dart';
import '../../business/business_controllers.dart';
import '../../business/business_validators.dart';
import '../../business/money.dart';
import '../../error_messages.dart';
import '../../models/business.dart';
import '../../models/owner_appointment.dart';
import '../../models/plain_date.dart';
import '../../models/practice.dart';
import '../../models/service.dart';
import '../../widgets/app_page.dart';
import '../../widgets/glass.dart';
import '../../widgets/load_view.dart';
import '../../widgets/page_widgets.dart';
import '../../widgets/time_format.dart';
import '../customer/confirm_form.dart';
import '../customer/labels.dart';
import '../customer/times_screen.dart';

/// With the appointment when one was added.
typedef BackToCalendar = void Function([OwnerAppointment? added]);

/// Someone who calls or walks in: who, what and with whom. The time is next.
class NewBookingScreen extends StatefulWidget {
  const NewBookingScreen({
    super.key,
    required this.controllers,
    required this.business,
    required this.backToCalendar,
    required this.openPractice,
  });

  final OwnerControllers controllers;
  final Business business;
  final BackToCalendar backToCalendar;
  final VoidCallback openPractice;

  @override
  State<NewBookingScreen> createState() => _NewBookingScreenState();
}

class _NewBookingScreenState extends State<NewBookingScreen> {
  /// The page customers see has exactly what can be booked.
  late final _practice = PracticeController(
    widget.controllers.practicesApi,
    widget.business.id,
  );
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _phone = TextEditingController();
  String? _serviceId;

  /// Null for anyone.
  String? _staffId;

  @override
  void initState() {
    super.initState();
    _practice.load();
  }

  @override
  void dispose() {
    _practice.dispose();
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _chooseTime(Service service) async {
    if (!_form.currentState!.validate()) return;
    final OwnerControllers(:practicesApi, :calendarApi) = widget.controllers;
    final phone = _phone.text.trim();
    final Guest guest = (
      name: _name.text.trim(),
      phone: phone.isEmpty ? null : phone,
    );
    final staffId = _staffId;
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => TimesScreen(
          create: () => GuestSlotsController(
            practicesApi,
            calendarApi,
            practiceId: widget.business.id,
            serviceId: service.id,
            staffId: staffId,
          ),
          confirm: (details, date, shown) => GuestConfirmScreen(
            controllers: widget.controllers,
            details: details,
            guest: guest,
            date: date,
            shown: shown,
            backToCalendar: widget.backToCalendar,
          ),
          gone: (error) => HintCard(
            icon: Icons.event_busy,
            title: 'This cannot be booked any more',
            message: loadError(error).message,
            actionLabel: 'Choose again',
            onAction: () => Navigator.pop(context),
          ),
          onGone: _practice.refresh,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AppPage(
    title: 'Add booking',
    body: LoadView(
      controller: _practice,
      gone: (_) => HintCard(
        icon: Icons.event_busy,
        title: 'Nothing can be booked yet',
        message:
            'You need a service, a staff member who offers it, and working '
            'hours for that staff member.',
        actionLabel: 'See what is missing',
        onAction: widget.openPractice,
      ),
      builder: _fields,
    ),
  );

  Widget _fields(BuildContext context, Practice practice) {
    // What was chosen may have been removed since.
    final service =
        practice.services.where((item) => item.id == _serviceId).firstOrNull ??
        practice.services.first;
    final staff = practice.staffOffering(service);
    if (!staff.any((member) => member.id == _staffId)) _staffId = null;
    return Form(
      key: _form,
      child: PageBody(
        children: [
          const Text('For someone who calls or walks in.'),
          const SizedBox(height: 16),
          TextFormField(
            controller: _name,
            validator: validateItemName,
            autovalidateMode: AutovalidateMode.onUnfocus,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(
              labelText: 'Name',
              errorMaxLines: 3,
            ),
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _phone,
            validator: validatePhone,
            autovalidateMode: AutovalidateMode.onUnfocus,
            keyboardType: TextInputType.phone,
            textInputAction: TextInputAction.done,
            decoration: const InputDecoration(
              labelText: 'Phone (optional)',
              helperText: 'So that you can reach them if something changes',
              helperMaxLines: 3,
              errorMaxLines: 3,
            ),
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            borderRadius: BorderRadius.circular(20),
            key: ValueKey('service ${service.id}'),
            initialValue: service.id,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Service'),
            items: [
              for (final item in practice.services)
                DropdownMenuItem(
                  value: item.id,
                  child: Text(
                    '${item.name}, ${formatDuration(item.durationMin)}',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: (id) => setState(() => _serviceId = id),
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<String?>(
            borderRadius: BorderRadius.circular(20),
            // Another service has other people.
            key: ValueKey('staff ${service.id} $_staffId'),
            initialValue: _staffId,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'With'),
            items: [
              const DropdownMenuItem(child: Text(anyoneLabel)),
              for (final member in staff)
                DropdownMenuItem(
                  value: member.id,
                  child: Text(member.name, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (id) => setState(() => _staffId = id),
          ),
          const SizedBox(height: 24),
          MainButton(
            label: 'Choose a time',
            onPressed: () => _chooseTime(service),
          ),
        ],
      ),
    );
  }
}

/// Everything about the booking, and the button that adds it.
class GuestConfirmScreen extends StatefulWidget {
  const GuestConfirmScreen({
    super.key,
    required this.controllers,
    required this.details,
    required this.guest,
    required this.date,
    required this.shown,
    required this.backToCalendar,
  });

  final OwnerControllers controllers;
  final BookingDetails details;
  final Guest guest;
  final PlainDate date;
  final ShownSlot shown;
  final BackToCalendar backToCalendar;

  @override
  State<GuestConfirmScreen> createState() => _GuestConfirmScreenState();
}

class _GuestConfirmScreenState extends State<GuestConfirmScreen> {
  late final _booking = BookingController<OwnerAppointment>(
    widget.details,
    widget.shown.slot,
    guest: widget.guest,
    practicesApi: widget.controllers.practicesApi,
    attempts: widget.controllers.attempts,
    send: (request) => widget.controllers.calendarApi.book(
      guest: widget.guest,
      requestId: request.requestId,
      serviceId: request.choice.serviceId,
      staffId: request.choice.staffId,
      startsAt: request.choice.startsAt,
      priceCents: request.priceCents,
      currency: request.currency,
      durationMin: request.durationMin,
    ),
  );
  late OwnerAppointment _added;

  @override
  void dispose() {
    _booking.dispose();
    super.dispose();
  }

  String _length(BookingDetails details) =>
      formatDuration(details.service.durationMin);
  String _price(BookingDetails details) =>
      formatPrice(details.service.priceCents, details.practice.currency);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _booking,
    builder: (context, _) {
      final details = _booking.details;
      return ConfirmForm(
        customer: null,
        title: 'Check and add',
        startsAt: widget.shown.slot.startsAt,
        label: 'Add booking',
        busyLabel: 'Adding...',
        send: () async => _added = await _booking.book(),
        describe: (error) => bookError(
          error,
          newOffer:
              '${_length(_booking.details)} for ${_price(_booking.details)}',
          byOwner: true,
        ),
        onDone: () => widget.backToCalendar(_added),
        steps: {NextStep.calendar: widget.backToCalendar},
        maybeSentMessage: maybeAddedMessage,
        details: [
          DetailsList([
            ('Name', widget.guest.name),
            ('Phone', widget.guest.phone ?? 'Not given'),
            ('Service', details.service.name),
            ('With', details.member?.name ?? anyoneLabel),
            ('Date', widget.date.label),
            (
              'Time',
              '${slotLabel(context, widget.shown)}, '
                  '${cityTime(details.timezone)}',
            ),
            ('Length', _length(details)),
            ('Price', _price(details)),
          ]),
        ],
      );
    },
  );
}
