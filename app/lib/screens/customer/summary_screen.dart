import 'package:material_ui/material_ui.dart';

import '../../booking/booking_controller.dart';
import '../../booking/customer_data.dart';
import '../../browse/slots_controller.dart';
import '../../business/money.dart';
import '../../error_messages.dart';
import '../../models/appointment.dart';
import '../../models/plain_date.dart';
import '../../widgets/app_page.dart';
import '../../widgets/page_widgets.dart';
import '../../widgets/time_format.dart';
import 'appointments_screen.dart';
import 'booked_screen.dart';
import 'confirm_form.dart';
import 'labels.dart';

/// Everything about the choice, and the button that books it.
class SummaryScreen extends StatefulWidget {
  const SummaryScreen({
    super.key,
    required this.customer,
    required this.details,
    required this.date,
    required this.shown,
    required this.backToPractice,
  });

  /// Null for an owner's preview, because only customers can book.
  final CustomerData? customer;
  final BookingDetails details;
  final PlainDate date;
  final ShownSlot shown;
  final VoidCallback backToPractice;

  @override
  State<SummaryScreen> createState() => _SummaryScreenState();
}

class _SummaryScreenState extends State<SummaryScreen> {
  late final _booking = switch (widget.customer) {
    final customer? => BookingController(
      widget.details,
      widget.shown.slot,
      practicesApi: customer.practicesApi,
      attempts: customer.attempts,
      send: (request) => customer.appointmentsApi.book(
        requestId: request.requestId,
        practiceId: request.choice.practiceId,
        serviceId: request.choice.serviceId,
        staffId: request.choice.staffId,
        startsAt: request.choice.startsAt,
        priceCents: request.priceCents,
        currency: request.currency,
        durationMin: request.durationMin,
      ),
    ),
    null => null,
  };
  late Appointment _booked;

  @override
  void dispose() {
    _booking?.dispose();
    super.dispose();
  }

  /// Back from there goes home, because this choice is finished.
  void _showBooked(CustomerData customer) => Navigator.pushAndRemoveUntil(
    context,
    MaterialPageRoute<void>(
      builder: (_) => BookedScreen(customer: customer, appointment: _booked),
    ),
    (route) => route.isFirst,
  );

  String _offer(BookingDetails details) =>
      '${formatDuration(details.service.durationMin)} for '
      '${formatPrice(details.service.priceCents, details.practice.currency)}';

  @override
  Widget build(BuildContext context) {
    final customer = widget.customer;
    final booking = _booking;
    if (customer == null || booking == null) {
      return AppPage(
        title: 'Preview',
        body: PageBody(
          children: [
            const HintCard(
              icon: Icons.info_outline,
              title: 'Only customers can book',
              message:
                  'This is a preview. Customers see a button here to book this '
                  'appointment.',
            ),
            const SizedBox(height: 16),
            _details(widget.details),
          ],
        ),
      );
    }
    return ListenableBuilder(
      listenable: booking,
      builder: (context, _) => ConfirmForm(
        customer: customer,
        title: 'Check and book',
        startsAt: widget.shown.slot.startsAt,
        label: 'Book appointment',
        busyLabel: 'Booking...',
        send: () async => _booked = await booking.book(),
        describe: (error) =>
            bookError(error, newOffer: _offer(booking.details)),
        onDone: () => _showBooked(customer),
        steps: {
          NextStep.appointments: () => Navigator.push(
            context,
            MaterialPageRoute<void>(
              builder: (_) => AppointmentsScreen(customer: customer),
            ),
          ),
          NextStep.practice: widget.backToPractice,
        },
        details: [
          _details(booking.details),
          const SizedBox(height: 8),
          const Text('The practice will see your name and email address.'),
        ],
        maybeSentMessage: maybeBookedMessage,
      ),
    );
  }

  Widget _details(BookingDetails details) {
    final BookingDetails(:practice, :service) = details;
    return DetailsList([
      ('Practice', '${practice.name}\n${practice.address}'),
      ('Service', service.name),
      ('With', _who(details)),
      ('Date', widget.date.label),
      (
        'Time',
        '${slotLabel(context, widget.shown)}, ${cityTime(practice.timezone)}',
      ),
      ('Length', formatDuration(service.durationMin)),
      ('Price', formatPrice(service.priceCents, practice.currency)),
    ]);
  }

  String _who(BookingDetails details) {
    if (details.member case final member?) return member.name;
    final free = [
      for (final member in details.practice.staff)
        if (widget.shown.slot.staffIds.contains(member.id)) member.name,
    ];
    return free.isEmpty
        ? anyoneLabel
        : '$anyoneLabel (free then: ${free.join(', ')})';
  }
}
