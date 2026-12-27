import 'package:material_ui/material_ui.dart';

import '../../api/business_api.dart';
import '../../business/business_controllers.dart';
import '../../business/business_validators.dart';
import '../../logic/load_controller.dart';
import '../../models/days_off.dart';
import '../../models/plain_date.dart';
import '../../widgets/editor_screen.dart';
import '../../widgets/form_controller.dart';
import '../../widgets/picker_field.dart';

const _daysAhead = 3 * 366;

class DaysOffForm extends StatefulWidget {
  const DaysOffForm({super.key, required this.daysOff});

  final DaysOffController daysOff;

  @override
  State<DaysOffForm> createState() => _DaysOffFormState();
}

class _DaysOffFormState extends State<DaysOffForm> {
  final _form = FormController();
  final _attempt = CreateAttempt<DaysOffDetails>();
  PlainDate? _start;
  PlainDate? _end;

  @override
  void dispose() {
    _form.dispose();
    super.dispose();
  }

  PlainDate get _today => PlainDate.fromDateTime(DateTime.now());

  Future<PlainDate?> _pick({
    required String title,
    required PlainDate initial,
    required PlainDate first,
    required PlainDate last,
  }) async {
    // The picker refuses to open on a date outside its range.
    final opensOn = initial.isBefore(first)
        ? first
        : last.isBefore(initial)
        ? last
        : initial;
    final picked = await showDatePicker(
      context: context,
      useRootNavigator: false,
      helpText: title,
      initialDate: opensOn.toDateTime(),
      firstDate: first.toDateTime(),
      lastDate: last.toDateTime(),
    );
    return picked == null ? null : PlainDate.fromDateTime(picked);
  }

  Future<void> _pickStart() async {
    final start = await _pick(
      title: 'First day off',
      initial: _start ?? _today,
      // Days off may already have started.
      first: _today.addDays(-maxDaysOff),
      last: _today.addDays(_daysAhead),
    );
    if (start == null || !mounted) return;
    setState(() {
      _start = start;
      // One day off is the most common case.
      if (_end == null || _end!.isBefore(start)) _end = start;
    });
    // The last day may be wrong only because of the first.
    _form['startDate'].changed();
    _form['endDate'].changed();
  }

  Future<void> _pickEnd() async {
    // The date at the practice can be up to two days behind this device, so
    // the server decides about dates that close to today.
    final earliest = _today.addDays(-2);
    final start = _start;
    final end = await _pick(
      title: 'Last day off',
      initial: _end ?? start ?? _today,
      first: start != null && earliest.isBefore(start) ? start : earliest,
      last: _today.addDays(_daysAhead + maxDaysOff),
    );
    if (end == null || !mounted) return;
    setState(() => _end = end);
    _form['startDate'].changed();
    _form['endDate'].changed();
  }

  @override
  Widget build(BuildContext context) => EditorScreen<DaysOff>(
    form: _form,
    title: 'Add days off',
    dirty: _start != null || _end != null,
    onChanged: () => setState(() {}),
    onSave: () =>
        widget.daysOff.create((start: _start!, end: _end!), attempt: _attempt),
    builder: (context, _) => [
      FormField<void>(
        key: _form['startDate'].key,
        validator: _form['startDate'].check(
          (_) => _start == null ? 'Choose the first day' : null,
        ),
        builder: (field) => PickerField(
          label: 'First day off',
          value: _start?.label,
          icon: Icons.calendar_today,
          onPressed: _pickStart,
          focusNode: _form['startDate'].focus,
          errorText: field.errorText,
        ),
      ),
      const SizedBox(height: 16),
      FormField<void>(
        key: _form['endDate'].key,
        validator: _form['endDate'].check((_) => validateDaysOff(_start, _end)),
        builder: (field) => PickerField(
          label: 'Last day off',
          value: _end?.label,
          icon: Icons.calendar_today,
          onPressed: _pickEnd,
          focusNode: _form['endDate'].focus,
          errorText: field.errorText,
          helperText: 'Both days are included. Use the same day for one day.',
        ),
      ),
    ],
  );
}
