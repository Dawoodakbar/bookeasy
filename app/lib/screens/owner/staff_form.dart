import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../api/api_error_code.dart';
import '../../api/api_exception.dart';
import '../../api/business_api.dart';
import '../../business/business_controllers.dart';
import '../../business/business_validators.dart';
import '../../error_messages.dart';
import '../../logic/load_controller.dart';
import '../../models/staff_member.dart';
import '../../widgets/editor_screen.dart';
import '../../widgets/form_controller.dart';

/// Adds a staff member, or edits [member]. Closes with the new member.
class StaffForm extends StatefulWidget {
  const StaffForm({super.key, required this.controllers, this.member});

  final OwnerControllers controllers;
  final StaffMember? member;

  @override
  State<StaffForm> createState() => _StaffFormState();
}

class _StaffFormState extends State<StaffForm> {
  final _form = FormController();
  final _attempt = CreateAttempt<StaffDetails>();
  late final _name = TextEditingController(text: widget.member?.name);
  late Set<String> _serviceIds = {...?widget.member?.serviceIds};

  @override
  void dispose() {
    _form.dispose();
    _name.dispose();
    super.dispose();
  }

  bool get _dirty =>
      _name.text != (widget.member?.name ?? '') ||
      !setEquals(_serviceIds, widget.member?.serviceIds ?? const {});

  Future<StaffMember?> _save() async {
    final OwnerControllers(:staff, :services) = widget.controllers;
    final StaffDetails details = (
      name: _name.text.trim(),
      serviceIds: await services.keepActive(_serviceIds),
    );
    try {
      if (widget.member case final member?) {
        await staff.update(member.id, details);
        return null;
      }
      return await staff.create(details, attempt: _attempt);
    } on ApiException catch (error) {
      // A service may have been removed on another device.
      if (error.code == ApiErrorCode.invalidInput) await services.refresh();
      rethrow;
    }
  }

  void _toggle(String id, bool? offered) {
    setState(
      () => _serviceIds = offered ?? false
          ? {..._serviceIds, id}
          : _serviceIds.difference({id}),
    );
    _form['serviceIds'].changed();
  }

  @override
  Widget build(BuildContext context) => EditorScreen<StaffMember?>(
    form: _form,
    limitMessage: staffLimitMessage,
    title: widget.member == null ? 'Add staff' : 'Edit staff',
    dirty: _dirty,
    onChanged: () => setState(() {}),
    onSave: _save,
    builder: (context, save) => [
      TextFormField(
        key: _form['name'].key,
        controller: _name,
        focusNode: _form['name'].focus,
        validator: _form['name'].check(validateItemName),
        onChanged: _form['name'].changed,
        textCapitalization: TextCapitalization.words,
        textInputAction: TextInputAction.done,
        onFieldSubmitted: (_) => save(),
        decoration: const InputDecoration(
          labelText: 'Name',
          hintText: 'Such as Dr. Sara Khan',
          errorMaxLines: 3,
        ),
      ),
      const SizedBox(height: 24),
      Text('Services offered', style: Theme.of(context).textTheme.titleMedium),
      ListenableBuilder(
        listenable: widget.controllers.services,
        builder: (context, _) {
          final services = widget.controllers.services.value ?? const [];
          return FormField<void>(
            key: _form['serviceIds'].key,
            validator: _form['serviceIds'].check(
              (_) => _serviceIds.length > maxServicesPerStaff
                  ? 'Choose at most $maxServicesPerStaff services'
                  : null,
            ),
            builder: (field) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (services.isEmpty)
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text(
                      'There are no services yet. You can choose them later.',
                    ),
                  ),
                for (final (index, service) in services.indexed)
                  CheckboxListTile(
                    focusNode: index == 0 ? _form['serviceIds'].focus : null,
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    title: Text(service.name),
                    value: _serviceIds.contains(service.id),
                    onChanged: (offered) => _toggle(service.id, offered),
                  ),
                if (field.errorText case final error?)
                  Text(
                    error,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    ],
  );
}
