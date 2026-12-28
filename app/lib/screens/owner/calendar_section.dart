import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../business/business_controllers.dart';
import '../../business/calendar_controllers.dart';
import '../../logic/load_controller.dart';
import '../../models/appointment.dart';
import '../../models/business.dart';
import '../../models/owner_appointment.dart';
import '../../models/plain_date.dart';
import '../../widgets/day_strip.dart';
import '../../widgets/load_view.dart';
import '../../widgets/page_widgets.dart';
import '../../widgets/refresh_on_return.dart';
import '../../widgets/time_format.dart';
import '../customer/labels.dart';
import 'calendar_labels.dart';
import 'new_booking_screen.dart';
import 'owner_appointment_screen.dart';

/// The owner's day or week.
class CalendarSection extends StatefulWidget {
  const CalendarSection({
    super.key,
    required this.controllers,
    required this.business,
    required this.openPractice,
  });

  /// How often it updates while it is open.
  static const updateInterval = Duration(minutes: 1);

  /// From here on, a week is shown as seven columns.
  static const columnsBreakpoint = 900.0;

  final OwnerControllers controllers;
  final Business business;
  final VoidCallback openPractice;

  @override
  State<CalendarSection> createState() => _CalendarSectionState();
}

class _CalendarSectionState extends State<CalendarSection>
    with RefreshOnReturn {
  late final Timer _timer;

  CalendarController get _calendar => widget.controllers.calendar;

  @override
  CalendarController get shown => _calendar;

  @override
  void initState() {
    super.initState();
    // After this frame, because others listen to the same controller.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _calendar.value == null ? _calendar.load() : update();
    });
    // Customers book, and appointments start and end.
    _timer = Timer.periodic(CalendarSection.updateInterval, (_) => update());
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  void _open(OwnerAppointment appointment) => open<void>(
    OwnerAppointmentScreen(
      api: widget.controllers.calendarApi,
      id: appointment.id,
    ),
  );

  Future<void> _add() async {
    final thisPage = ModalRoute.of(context);
    OwnerAppointment? added;
    void backToCalendar([OwnerAppointment? appointment]) {
      added = appointment;
      Navigator.popUntil(context, (route) => route == thisPage);
    }

    await open<void>(
      NewBookingScreen(
        controllers: widget.controllers,
        business: widget.business,
        backToCalendar: backToCalendar,
        openPractice: () {
          backToCalendar();
          widget.openPractice();
        },
      ),
    );
    final appointment = added;
    if (appointment == null || !mounted) return;
    _calendar.select(appointment.date);
    // After a lost answer, it may have been changed in the meantime.
    final isBooked = appointment.status == AppointmentStatus.booked;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            '${appointment.person.name}: ${whenLabel(context, appointment)}, '
            'with ${appointment.staff.name}. '
            '${isBooked ? 'Booked.' : 'This was added before, and is now '
                      '${ownerStatusLabel(appointment).toLowerCase()}.'}',
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_calendar, widget.controllers.staff]),
    builder: (context, _) => LayoutBuilder(
      builder: (context, constraints) {
        final columns =
            _calendar.showsWeek &&
            constraints.maxWidth >= CalendarSection.columnsBreakpoint;
        return PageBody(
          onRefresh: refresh,
          maxWidth: columns ? 1400 : 720,
          children: [
            SectionHeader(
              'Calendar',
              action: FilledButton.icon(
                onPressed: _add,
                icon: const Icon(Icons.add),
                label: const Text('Add booking'),
              ),
            ),
            if (_calendar.selected case final selected?) ...[
              _tools(),
              const SizedBox(height: 8),
              WeekHeader(
                days: _calendar.week,
                previousLabel: 'Week before',
                nextLabel: 'Week after',
                onPrevious: () => _calendar.select(selected.addDays(-7)),
                onNext: () => _calendar.select(selected.addDays(7)),
              ),
              const SizedBox(height: 8),
              if (!_calendar.showsWeek) ...[
                DayStrip(
                  days: _calendar.week,
                  selected: selected,
                  markOf: _markOf,
                  onSelect: _calendar.select,
                ),
                const SizedBox(height: 24),
              ],
            ],
            LoadView(
              controller: _calendar,
              builder: (context, week) => _calendar.showsWeek
                  ? _week(week, columns: columns)
                  : _day(week, _calendar.selected!),
            ),
          ],
        );
      },
    ),
  );

  /// Day or week, back to today, and one staff member or everyone.
  Widget _tools() {
    final today = _calendar.today;
    final people = _people();
    return Wrap(
      spacing: 12,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        SegmentedButton<bool>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: false, label: Text('Day')),
            ButtonSegment(value: true, label: Text('Week')),
          ],
          selected: {_calendar.showsWeek},
          onSelectionChanged: (choice) => _calendar.showsWeek = choice.single,
        ),
        OutlinedButton(
          onPressed: today == null || today == _calendar.selected
              ? null
              : () => _calendar.select(today),
          child: const Text('Today'),
        ),
        if (people.length > 1 || _calendar.staffId != null)
          DropdownMenu<String?>(
            key: ValueKey(people.values.join('\n')),
            label: const Text('Staff'),
            initialSelection: _calendar.staffId,
            requestFocusOnTap: false,
            onSelected: (id) => _calendar.staffId = id,
            dropdownMenuEntries: [
              const DropdownMenuEntry(value: null, label: 'Everyone'),
              for (final MapEntry(key: id, value: name) in people.entries)
                DropdownMenuEntry(value: id, label: name),
            ],
          ),
      ],
    );
  }

  /// Everyone who works here, and those in this week who do not any more.
  Map<String, String> _people() => {
    for (final member in widget.controllers.staff.value ?? const [])
      member.id: member.name,
    for (final day in _calendar.value?.days.values ?? const <Never>[])
      for (final appointment in day)
        appointment.staff.id: appointment.staff.name,
  };

  DayMark _markOf(PlainDate date) {
    final count = _calendar.on(date)?.where(_isOn).length;
    return (
      isMarked: count == null ? null : count > 0,
      label: switch (count) {
        null => _calendar.state is LoadFailed ? 'not loaded' : 'loading',
        0 => 'no appointments',
        1 => '1 appointment',
        _ => '$count appointments',
      },
    );
  }

  static bool _isOn(OwnerAppointment appointment) =>
      appointment.status != AppointmentStatus.cancelled;

  String _title(CalendarWeek week, PlainDate date) =>
      date == week.today ? 'Today, ${date.label}' : date.label;

  Widget _day(CalendarWeek week, PlainDate date) {
    final all = _calendar.on(date) ?? const [];
    final cancelled = all.where((appointment) => !_isOn(appointment)).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(liveRegion: true, child: SectionHeader(_title(week, date))),
        if (all.length == cancelled.length)
          HintCard(
            icon: Icons.event_available_outlined,
            title: 'Nothing booked',
            message: widget.business.bookable
                ? 'Bookings by customers appear here by themselves. You can '
                      'add someone who calls or walks in.'
                : 'Customers cannot find your practice yet.',
            actionLabel: widget.business.bookable ? null : 'Go to practice',
            onAction: widget.openPractice,
          ),
        for (final appointment in all.where(_isOn)) _card(appointment),
        if (cancelled.isNotEmpty) ...[
          const SizedBox(height: 16),
          const SectionHeader('Cancelled'),
          for (final appointment in cancelled) _card(appointment),
        ],
      ],
    );
  }

  Widget _card(OwnerAppointment appointment) => Card.outlined(
    margin: const EdgeInsets.only(bottom: 8),
    clipBehavior: Clip.antiAlias,
    child: ListTile(
      leading: Icon(ownerStatusIcon(appointment)),
      title: Text(
        '${fromToLabel(context, appointment)}\n${appointment.person.name}',
      ),
      subtitle: Text(
        '${appointment.service.name} with ${appointment.staff.name}\n'
        '${ownerStatusLabel(appointment)}',
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => _open(appointment),
    ),
  );

  /// Cancelled ones are only in the day, so that the week stays easy to read.
  Widget _week(CalendarWeek week, {required bool columns}) {
    final days = [
      for (final date in week.days.keys)
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _dayButton(week, date, short: columns),
            const SizedBox(height: 4),
            if (_calendar.on(date)!.any(_isOn))
              for (final appointment in _calendar.on(date)!.where(_isOn))
                columns ? _smallCard(appointment) : _card(appointment)
            else
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                child: Text('Nothing booked'),
              ),
            if (!columns) const SizedBox(height: 16),
          ],
        ),
    ];
    if (!columns) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: days,
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (i, day) in days.indexed) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(child: day),
        ],
      ],
    );
  }

  /// The heading of a day in the week, which opens it.
  Widget _dayButton(CalendarWeek week, PlainDate date, {required bool short}) {
    final isToday = date == week.today;
    void onPressed() {
      _calendar.showsWeek = false;
      _calendar.select(date);
    }

    final label = Text(
      short ? '${date.weekdayLabel} ${date.day}' : _title(week, date),
      semanticsLabel: _title(week, date),
    );
    return Align(
      alignment: Alignment.centerLeft,
      child: isToday
          ? FilledButton.tonal(
              style: FilledButton.styleFrom(minimumSize: const Size(64, 48)),
              onPressed: onPressed,
              child: label,
            )
          : TextButton(
              style: TextButton.styleFrom(minimumSize: const Size(64, 48)),
              onPressed: onPressed,
              child: label,
            ),
    );
  }

  Widget _smallCard(OwnerAppointment appointment) => Card.outlined(
    margin: const EdgeInsets.only(bottom: 8),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: () => _open(appointment),
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              formatMinutes(context, appointment.startTime),
              style: Theme.of(context).textTheme.titleSmall,
            ),
            Text(appointment.person.name),
            Text(
              '${appointment.service.name}\n${appointment.staff.name}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            if (appointment.hasStarted)
              Text(
                ownerStatusLabel(appointment),
                style: Theme.of(context).textTheme.labelMedium,
              ),
          ],
        ),
      ),
    ),
  );
}
