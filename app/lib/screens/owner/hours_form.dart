import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../business/business_controllers.dart';
import '../../business/business_validators.dart';
import '../../business/week.dart';
import '../../models/work_period.dart';
import '../../widgets/editor_screen.dart';
import '../../widgets/form_controller.dart';
import '../../widgets/time_format.dart';

/// Edits a whole week of working hours and saves it in one go.
class HoursForm extends StatefulWidget {
  const HoursForm({super.key, required this.hours});

  final WorkingHoursController hours;

  @override
  State<HoursForm> createState() => _HoursFormState();
}

class _HoursFormState extends State<HoursForm> {
  final _form = FormController();
  late final List<WorkPeriod> _initial;
  late List<WorkPeriod> _week;

  @override
  void initState() {
    super.initState();
    _week = _initial = sortPeriods(widget.hours.value ?? const []);
  }

  @override
  void dispose() {
    _form.dispose();
    super.dispose();
  }

  void _change(List<WorkPeriod> week) {
    setState(() => _week = week);
    _form['workingHours'].changed();
    for (final weekday in displayedWeekdays) {
      if (validateDay(week.onDay(weekday)) == null) {
        _form[weekdayNames[weekday]].changed();
      }
    }
  }

  Future<void> _pickTime(WorkPeriod period, {required bool isStart}) async {
    final minutes = isStart ? period.start : period.end;
    final picked = await showTimePicker(
      context: context,
      useRootNavigator: false,
      helpText:
          '${weekdayNames[period.weekday]}: ${isStart ? 'start' : 'end'} time',
      initialTime: TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60),
    );
    if (picked == null || !mounted) return;
    final value = picked.hour * 60 + picked.minute;
    _change(
      _week.replacing(
        period,
        isStart ? period.copyWith(start: value) : period.copyWith(end: value),
      ),
    );
  }

  Future<void> _copy(int weekday) async {
    final targets = await showDialog<Set<int>>(
      context: context,
      useRootNavigator: false,
      builder: (_) => _CopyDialog(source: weekday),
    );
    if (targets != null && mounted) _change(_week.copyingDay(weekday, targets));
  }

  @override
  Widget build(BuildContext context) => EditorScreen<void>(
    form: _form,
    title: 'Weekly hours',
    dirty: !listEquals(sortPeriods(_week), _initial),
    onChanged: () => setState(() {}),
    onSave: () => widget.hours.save(sortPeriods(_week)),
    builder: (context, _) => [
      const Text(
        'Add a second period for a break in the middle of the day. A day '
        'without hours is closed.',
      ),
      const SizedBox(height: 16),
      _serverError(context),
      for (final weekday in displayedWeekdays) _day(context, weekday),
    ],
  );

  /// The server checks the week as a whole, so it does not name a day.
  Widget _serverError(BuildContext context) => FormField<void>(
    key: _form['workingHours'].key,
    validator: _form['workingHours'].check(),
    builder: (field) => switch (field.errorText) {
      final error? => Focus(
        focusNode: _form['workingHours'].focus,
        child: Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Semantics(
            liveRegion: true,
            child: Text(
              error,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        ),
      ),
      null => const SizedBox.shrink(),
    },
  );

  Widget _day(BuildContext context, int weekday) {
    final theme = Theme.of(context);
    final name = weekdayNames[weekday];
    final periods = _week.onDay(weekday);
    final error = validateDay(periods);
    final day = _form[name];

    return Card.outlined(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: FormField<void>(
          key: day.key,
          // The mistake is always visible; this only stops saving it.
          validator: day.check((_) => validateDay(_week.onDay(weekday))),
          builder: (_) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                child: Text(name, style: theme.textTheme.titleMedium),
              ),
              if (periods.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: Text('Closed'),
                ),
              for (final (index, period) in periods.indexed)
                _period(
                  context,
                  name,
                  period,
                  focus: index == 0 ? day.focus : null,
                ),
              if (error != null)
                Semantics(
                  liveRegion: true,
                  child: Text(
                    error,
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                ),
              Wrap(
                spacing: 8,
                children: [
                  if (periods.length < maxPeriodsPerDay)
                    TextButton.icon(
                      onPressed: () => _change(_week.withNewPeriod(weekday)),
                      icon: const Icon(Icons.add),
                      label: Text(
                        'Add hours',
                        semanticsLabel: 'Add hours on $name',
                      ),
                    ),
                  if (periods.isNotEmpty)
                    TextButton.icon(
                      onPressed: () => _copy(weekday),
                      icon: const Icon(Icons.copy),
                      label: Text(
                        'Copy to other days',
                        semanticsLabel: 'Copy $name to other days',
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _period(
    BuildContext context,
    String day,
    WorkPeriod period, {
    FocusNode? focus,
  }) {
    Widget time(String label, int minutes, {required bool isStart}) {
      final text = formatMinutes(context, minutes);
      return OutlinedButton(
        focusNode: isStart ? focus : null,
        onPressed: () => _pickTime(period, isStart: isStart),
        child: Text(text, semanticsLabel: '$day $label, $text'),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Wrap(
        spacing: 8,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          time('start', period.start, isStart: true),
          const ExcludeSemantics(child: Text('to')),
          time('end', period.end, isStart: false),
          IconButton(
            tooltip:
                'Remove $day ${formatMinutes(context, period.start)} to '
                '${formatMinutes(context, period.end)}',
            icon: const Icon(Icons.close),
            onPressed: () => _change(_week.replacing(period, null)),
          ),
        ],
      ),
    );
  }
}

class _CopyDialog extends StatefulWidget {
  const _CopyDialog({required this.source});

  final int source;

  @override
  State<_CopyDialog> createState() => _CopyDialogState();
}

class _CopyDialogState extends State<_CopyDialog> {
  final _targets = <int>{};

  late final _others = [
    for (final weekday in displayedWeekdays)
      if (weekday != widget.source) weekday,
  ];

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: Text('Copy ${weekdayNames[widget.source]} to'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('This replaces the hours on the days you choose.'),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('All other days'),
          value: _targets.length == _others.length,
          onChanged: (all) => setState(() {
            _targets.clear();
            if (all ?? false) _targets.addAll(_others);
          }),
        ),
        const Divider(),
        for (final weekday in _others)
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(weekdayNames[weekday]),
            value: _targets.contains(weekday),
            onChanged: (chosen) => setState(
              () => chosen ?? false
                  ? _targets.add(weekday)
                  : _targets.remove(weekday),
            ),
          ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      TextButton(
        onPressed: _targets.isEmpty
            ? null
            : () => Navigator.pop(context, _targets),
        child: const Text('Copy'),
      ),
    ],
  );
}
