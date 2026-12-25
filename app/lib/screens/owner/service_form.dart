import 'package:material_ui/material_ui.dart';

import '../../api/business_api.dart';
import '../../business/business_controllers.dart';
import '../../business/business_validators.dart';
import '../../business/money.dart';
import '../../logic/load_controller.dart';
import '../../models/service.dart';
import '../../widgets/editor_screen.dart';

/// Adds a service, or edits [service].
class ServiceForm extends StatefulWidget {
  const ServiceForm({
    super.key,
    required this.services,
    required this.currency,
    this.service,
  });

  final ServicesController services;
  final String currency;
  final Service? service;

  @override
  State<ServiceForm> createState() => _ServiceFormState();
}

class _ServiceFormState extends State<ServiceForm> {
  late final (String, String, String) _initial;
  final _attempt = CreateAttempt<ServiceDetails>();
  late final TextEditingController _name;
  late final TextEditingController _duration;
  late final TextEditingController _price;

  @override
  void initState() {
    super.initState();
    _initial = switch (widget.service) {
      final service? => (
        service.name,
        '${service.durationMin}',
        formatAmount(service.priceCents),
      ),
      null => ('', '30', ''),
    };
    final (name, duration, price) = _initial;
    _name = TextEditingController(text: name);
    _duration = TextEditingController(text: duration);
    _price = TextEditingController(text: price);
  }

  @override
  void dispose() {
    _name.dispose();
    _duration.dispose();
    _price.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final ServiceDetails details = (
      name: _name.text.trim(),
      durationMin: parseDuration(_duration.text)!,
      priceCents: parsePriceCents(_price.text)!,
    );
    if (widget.service case final service?) {
      await widget.services.update(service.id, details);
    } else {
      await widget.services.create(details, attempt: _attempt);
    }
  }

  @override
  Widget build(BuildContext context) => EditorScreen<void>(
    title: widget.service == null ? 'Add service' : 'Edit service',
    dirty: (_name.text, _duration.text, _price.text) != _initial,
    onChanged: () => setState(() {}),
    onSave: _save,
    builder: (context, save) => [
      TextFormField(
        controller: _name,
        validator: validateItemName,
        textCapitalization: TextCapitalization.sentences,
        textInputAction: TextInputAction.next,
        decoration: const InputDecoration(
          labelText: 'Name',
          hintText: 'Such as cleaning',
        ),
      ),
      const SizedBox(height: 16),
      TextFormField(
        controller: _duration,
        validator: validateDuration,
        keyboardType: TextInputType.number,
        textInputAction: TextInputAction.next,
        decoration: const InputDecoration(
          labelText: 'Length in minutes',
          helperText: '5 to 480, in steps of 5',
          helperMaxLines: 3,
          errorMaxLines: 3,
        ),
      ),
      const SizedBox(height: 16),
      TextFormField(
        controller: _price,
        validator: validatePrice,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        textInputAction: TextInputAction.done,
        onFieldSubmitted: (_) => save(),
        decoration: InputDecoration(
          labelText: 'Price in ${widget.currency}',
          helperText: 'Such as 2,500 or 49.99',
          helperMaxLines: 3,
          errorMaxLines: 3,
        ),
      ),
    ],
  );
}
