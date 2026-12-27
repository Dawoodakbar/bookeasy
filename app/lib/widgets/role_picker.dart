import 'package:material_ui/material_ui.dart';

import '../auth/validators.dart';
import '../models/user.dart';
import 'form_controller.dart';

class RolePicker extends StatelessWidget {
  const RolePicker({
    super.key,
    required this.field,
    required this.enabled,
    required this.onChanged,
  });

  final FieldHandle field;
  final bool enabled;
  final ValueChanged<UserRole?> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return FormField<UserRole>(
      key: field.key,
      validator: field.check(validateRole),
      builder: (state) {
        Widget option(UserRole role, String title, String subtitle) {
          final selected = state.value == role;
          return Card.outlined(
            margin: const EdgeInsets.only(top: 8),
            clipBehavior: Clip.antiAlias,
            color: selected ? theme.colorScheme.secondaryContainer : null,
            child: RadioListTile<UserRole>(
              value: role,
              focusNode: role == UserRole.customer ? field.focus : null,
              enabled: enabled,
              title: Text(title),
              subtitle: Text(subtitle),
            ),
          );
        }

        return RadioGroup<UserRole>(
          groupValue: state.value,
          onChanged: (role) {
            state.didChange(role);
            field.changed();
            onChanged(role);
          },
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('I am a...', style: theme.textTheme.titleSmall),
              option(
                UserRole.customer,
                'Customer',
                'I want to book dental appointments',
              ),
              option(
                UserRole.owner,
                'Business owner',
                'I run a dental practice',
              ),
              if (state.errorText case final error?)
                Padding(
                  padding: const EdgeInsets.only(left: 12, top: 8),
                  child: Text(
                    error,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
