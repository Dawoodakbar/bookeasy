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
import '../../widgets/log_out_button.dart';
import '../../widgets/picker_field.dart';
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
    if (timezone != null && mounted) setState(() => _timezone = timezone);
  }

  @override
  Widget build(BuildContext context) => EditorScreen<void>(
    title: _isSetUp ? 'Set up your practice' : 'Edit practice',
    closes: !_isSetUp,
    dirty: _dirty,
    onChanged: () => setState(() {}),
    onSave: _save,
    actions: (busy) => switch (widget.auth) {
      final auth? => [
        LogOutButton(
          auth: auth,
          inAppBar: true,
          // The practice may be saved by the time the user answers.
          enabled: !busy,
          confirm: _dirty ? () => confirmDiscard(context) : null,
        ),
        const SizedBox(width: 8),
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
        controller: _name,
        validator: validateItemName,
        textCapitalization: TextCapitalization.words,
        textInputAction: TextInputAction.next,
        decoration: const InputDecoration(labelText: 'Practice name'),
      ),
      const SizedBox(height: 16),
      TextFormField(
        controller: _address,
        validator: validateAddress,
        textCapitalization: TextCapitalization.words,
        keyboardType: TextInputType.multiline,
        minLines: 2,
        maxLines: 5,
        decoration: const InputDecoration(
          labelText: 'Address',
          alignLabelWithHint: true,
        ),
      ),
      const SizedBox(height: 16),
      FormField<void>(
        validator: (_) => _timezone == null ? 'Choose the time zone' : null,
        builder: (field) => PickerField(
          label: 'Time zone',
          value: switch (_timezone) {
            final timezone? => displayTimezone(timezone),
            null => null,
          },
          icon: Icons.search,
          onPressed: _pickTimezone,
          errorText: _timezone == null ? field.errorText : null,
          helperText: 'All appointments use the time at the practice.',
        ),
      ),
      const SizedBox(height: 16),
      DropdownButtonFormField<String>(
        initialValue: _currency,
        isExpanded: true,
        validator: (value) => value == null ? 'Choose the currency' : null,
        decoration: const InputDecoration(labelText: 'Currency'),
        items: [
          // Keeps an unknown currency, should the server ever send one.
          for (final code in {...currencies.keys, ?widget.business?.currency})
            DropdownMenuItem(
              value: code,
              child: Text(currencyLabel(code), overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: (currency) => setState(() => _currency = currency),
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
