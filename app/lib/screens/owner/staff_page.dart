import 'package:material_ui/material_ui.dart';

import '../../business/business_controllers.dart';
import '../../business/timezones.dart';
import '../../business/week.dart';
import '../../error_messages.dart';
import '../../models/days_off.dart';
import '../../models/staff_member.dart';
import '../../models/work_period.dart';
import '../../widgets/app_dialog.dart';
import '../../widgets/app_page.dart';
import '../../widgets/dialogs.dart';
import '../../widgets/load_view.dart';
import '../../widgets/page_widgets.dart';
import '../../widgets/time_format.dart';
import 'days_off_form.dart';
import 'hours_form.dart';
import 'staff_form.dart';
import 'staff_section.dart';

/// One staff member: services, weekly hours and days off.
class StaffPage extends StatefulWidget {
  const StaffPage({
    super.key,
    required this.controllers,
    required this.staffId,
    required this.timezone,
  });

  final OwnerControllers controllers;
  final String staffId;
  final String timezone;

  @override
  State<StaffPage> createState() => _StaffPageState();
}

class _StaffPageState extends State<StaffPage> {
  late final _hours = widget.controllers.workingHoursOf(widget.staffId);
  late final _daysOff = widget.controllers.daysOffOf(widget.staffId);

  @override
  void initState() {
    super.initState();
    _hours.load();
    _daysOff.load();
  }

  @override
  void dispose() {
    _hours.dispose();
    _daysOff.dispose();
    super.dispose();
  }

  void _push(Widget screen) =>
      Navigator.push(context, MaterialPageRoute<void>(builder: (_) => screen));

  Future<void> _remove(StaffMember member) async {
    final removed = await confirmRemove(
      context,
      title: 'Remove ${member.name}?',
      message: 'Patients will no longer be able to book them.',
      remove: () => widget.controllers.staff.remove(member.id),
      describe: (error) => removeError(
        error,
        hasAppointments: staffHasAppointments(member.name),
      ),
    );
    if (removed && mounted) Navigator.pop(context);
  }

  Future<void> _addDaysOff() async {
    final added = await Navigator.push(
      context,
      MaterialPageRoute<DaysOff>(
        builder: (_) => DaysOffForm(daysOff: _daysOff),
      ),
    );
    // Null when the answer was lost and the list showed that it was saved.
    final count = added?.appointmentCount;
    if (added == null || count == 0 || !mounted) return;
    await showDialog<void>(
      context: context,
      useRootNavigator: false,
      builder: (context) => AppDialog(
        title: switch (count) {
          null => 'Check for booked appointments',
          1 => '1 appointment stays booked',
          _ => '$count appointments stay booked',
        },
        content: Text(
          '${added.label} is saved, and nobody can book these days any more. '
          'Appointments that were already booked on these days are not '
          'cancelled. You can move or cancel them in the calendar. When '
          'you do, the app says who gets an email about it, and whom you have '
          'to tell yourself.',
        ),
        buttons: [
          (
            label: const Text('OK'),
            onPressed: () => Navigator.pop(context),
            kind: DialogButtonKind.main,
          ),
        ],
      ),
    );
  }

  void _removeDaysOff(DaysOff daysOff) => confirmRemove(
    context,
    title: 'Remove these days off?',
    message: daysOff.label,
    remove: () => _daysOff.remove(daysOff.id),
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      widget.controllers.staff,
      widget.controllers.services,
    ]),
    builder: (context, _) {
      final member = widget.controllers.staff.byId(widget.staffId);
      return AppPage(
        title: member?.name ?? 'Staff',
        body: member == null
            ? LoadView(
                controller: widget.controllers.staff,
                builder: (_, _) => const Center(
                  child: Text('This staff member is no longer there.'),
                ),
              )
            : PageBody(children: _sections(member)),
      );
    },
  );

  List<Widget> _sections(StaffMember member) => [
    SectionHeader(
      'Services offered',
      action: OutlinedButton(
        onPressed: () =>
            _push(StaffForm(controllers: widget.controllers, member: member)),
        child: const Text('Edit name and services'),
      ),
    ),
    ContentCard(
      children: [
        Text(
          serviceNames(member, widget.controllers.services.value ?? const []),
        ),
      ],
    ),
    const SizedBox(height: 32),
    LoadView(controller: _hours, builder: (_, periods) => _week(periods)),
    const SizedBox(height: 32),
    LoadView(controller: _daysOff, builder: (_, list) => _daysOffList(list)),
    const SizedBox(height: 24),
    Align(
      alignment: Alignment.centerLeft,
      child: TextButton.icon(
        style: TextButton.styleFrom(
          foregroundColor: Theme.of(context).colorScheme.error,
        ),
        onPressed: () => _remove(member),
        icon: const Icon(Icons.delete_outline),
        label: const Text('Remove staff member'),
      ),
    ),
  ];

  void _editHours() => _push(HoursForm(hours: _hours));

  Widget _week(List<WorkPeriod> periods) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SectionHeader(
        'Weekly hours',
        action: periods.isEmpty
            ? null
            : OutlinedButton(
                onPressed: _editHours,
                child: const Text('Edit hours'),
              ),
      ),
      if (periods.isEmpty)
        HintCard(
          icon: Icons.schedule,
          title: 'Next: set the working hours',
          message: 'Without hours, nobody can book this staff member.',
          actionLabel: 'Set hours',
          onAction: _editHours,
        )
      else
        ContentCard(
          children: [
            Text('Times are local to ${displayTimezone(widget.timezone)}.'),
            for (final weekday in displayedWeekdays)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: MergeSemantics(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 2, child: Text(weekdayNames[weekday])),
                      Expanded(
                        flex: 3,
                        child: Text(_dayText(periods.onDay(weekday))),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
    ],
  );

  String _dayText(List<WorkPeriod> periods) => periods.isEmpty
      ? 'Closed'
      : [
          for (final period in periods)
            '${formatMinutes(context, period.start)} to '
                '${formatMinutes(context, period.end)}',
        ].join('\n');

  Widget _daysOffList(List<DaysOff> list) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SectionHeader(
        'Days off',
        action: OutlinedButton(
          onPressed: _addDaysOff,
          child: const Text('Add days off'),
        ),
      ),
      ContentCard(
        children: [
          if (list.isEmpty) const Text('No days off are planned.'),
          for (final daysOff in list)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(daysOff.label),
              trailing: IconButton(
                tooltip: 'Remove ${daysOff.label}',
                icon: const Icon(Icons.delete_outline),
                onPressed: () => _removeDaysOff(daysOff),
              ),
            ),
        ],
      ),
    ],
  );
}
