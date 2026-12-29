import 'package:material_ui/material_ui.dart';

import '../../api/business_api.dart';
import '../../auth/auth_controller.dart';
import '../../business/business_controllers.dart';
import '../../business/business_validators.dart';
import '../../business/money.dart';
import '../../business/timezones.dart';
import '../../models/business.dart';
import '../../widgets/dialogs.dart';
import '../../widgets/editor_screen.dart';
import '../../widgets/form_controller.dart';
import '../../widgets/log_out_button.dart';
import '../../widgets/picker_field.dart';
import '../account/account_screen.dart';
import 'timezone_picker.dart';

/// Sets up the practice after the first login, or edits it later.
class PracticeForm extends StatefulWidget {
  const PracticeForm.setUp({
    super.key,
    required AuthController this.auth,
    required this.controllers,
  }) : business = null;

  const PracticeForm.edit({
    super.key,
    required this.controllers,
    required Business this.business,
  }) : auth = null;

  final OwnerControllers controllers;

  /// Set only during set up, where logging out is the only way to leave.
  final AuthController? auth;
  final Business? business;

  @override
  State<PracticeForm> createState() => _PracticeFormState();
}

class _PracticeFormState extends State<PracticeForm> {
  final _form = FormController();
  late final _name = TextEditingController(text: widget.business?.name);
  late final _address = TextEditingController(text: widget.business?.address);
  late String? _timezone = widget.business?.timezone;
  late String? _currency = widget.business?.currency;

  bool get _isSetUp => widget.business == null;

  bool get _dirty =>
      _name.text != (widget.business?.name ?? '') ||
      _address.text != (widget.business?.address ?? '') ||
      _timezone != widget.business?.timezone ||
      _currency != widget.business?.currency;

  @override
  void dispose() {
    _form.dispose();
    _name.dispose();
    _address.dispose();
    super.dispose();
  }

  Future<void> _save() {
    final BusinessDetails details = (
      name: _name.text.trim(),
      address: _address.text.trim(),
      timezone: _timezone!,
      currency: _currency!,
    );
    final controller = widget.controllers.business;
    return _isSetUp ? controller.create(details) : controller.update(details);
  }

  Future<void> _pickTimezone() async {
    final timezone = await Navigator.push(
      context,
      MaterialPageRoute<String>(
        builder: (_) => TimezonePicker(timezones: widget.controllers.timezones),
      ),
    );
    if (timezone == null || !mounted) return;
    setState(() => _timezone = timezone);
    _form['timezone'].changed();
  }

  @override
  Widget build(BuildContext context) => EditorScreen<void>(
    form: _form,
    title: _isSetUp ? 'Set up your practice' : 'Edit practice',
    closes: !_isSetUp,
    dirty: _dirty,
    onChanged: () => setState(() {}),
    onSave: _save,
    actions: (busy) => switch (widget.auth) {
      final auth? => [
        AccountButton(auth: auth, enabled: !busy),
        LogOutButton(
          auth: auth,
          inAppBar: true,
          // The practice may be saved by the time the user answers.
          enabled: !busy,
          confirm: _dirty
              ? () => confirmDiscard(context, maybeSaved: _form.maybeSaved)
              : null,
        ),
      ],
      null => null,
    },
    builder: (context, _) => [
      if (_isSetUp) ...[
        const Text(
          'Tell us about your practice. You can change this later. Services '
          'and staff come next.',
        ),
        const SizedBox(height: 24),
      ],
      TextFormField(
        key: _form['name'].key,
        controller: _name,
        focusNode: _form['name'].focus,
        validator: _form['name'].check(validateItemName),
        onChanged: _form['name'].changed,
        textCapitalization: TextCapitalization.words,
        textInputAction: TextInputAction.next,
        decoration: const InputDecoration(
          labelText: 'Practice name',
          errorMaxLines: 3,
        ),
      ),
      const SizedBox(height: 16),
      TextFormField(
        key: _form['address'].key,
        controller: _address,
        focusNode: _form['address'].focus,
        validator: _form['address'].check(validateAddress),
        onChanged: _form['address'].changed,
        textCapitalization: TextCapitalization.words,
        keyboardType: TextInputType.multiline,
        minLines: 2,
        maxLines: 5,
        decoration: const InputDecoration(
          labelText: 'Address',
          errorMaxLines: 3,
          alignLabelWithHint: true,
        ),
      ),
      const SizedBox(height: 16),
      FormField<void>(
        key: _form['timezone'].key,
        validator: _form['timezone'].check(
          (_) => _timezone == null ? 'Choose the time zone' : null,
        ),
        builder: (field) => PickerField(
          label: 'Time zone',
          value: switch (_timezone) {
            final timezone? => displayTimezone(timezone),
            null => null,
          },
          icon: Icons.search,
          onPressed: _pickTimezone,
          errorText: field.errorText,
          focusNode: _form['timezone'].focus,
          helperText: 'All appointments use the time at the practice.',
        ),
      ),
      const SizedBox(height: 16),
      DropdownButtonFormField<String>(
        borderRadius: BorderRadius.circular(20),
        initialValue: _currency,
        isExpanded: true,
        key: _form['currency'].key,
        focusNode: _form['currency'].focus,
        validator: _form['currency'].check(
          (value) => value == null ? 'Choose the currency' : null,
        ),
        decoration: const InputDecoration(
          labelText: 'Currency',
          errorMaxLines: 3,
        ),
        items: [
          // Keeps an unknown currency, should the server ever send one.
          for (final code in {...currencies.keys, ?widget.business?.currency})
            DropdownMenuItem(
              value: code,
              child: Text(currencyLabel(code), overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: (currency) {
          setState(() => _currency = currency);
          _form['currency'].changed();
        },
      ),
      if (widget.business case final business?
          when business.currency != _currency) ...[
        const SizedBox(height: 16),
        Semantics(
          liveRegion: true,
          child: Text(
            'Prices are relabelled, not converted. '
            '${formatPrice(250000, business.currency)} becomes '
            '${formatPrice(250000, _currency!)}. Check your prices after '
            'saving.',
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ),
      ],
    ],
  );
}
