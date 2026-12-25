import 'package:material_ui/material_ui.dart';

import '../auth/validators.dart';
import '../models/user.dart';

class RolePicker extends StatelessWidget {
  const RolePicker({super.key, required this.enabled, required this.onChanged});

  final bool enabled;
  final ValueChanged<UserRole?> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return FormField<UserRole>(
      validator: validateRole,
      builder: (field) {
        Widget option(UserRole role, String title, String subtitle) {
          final selected = field.value == role;
          return Card.outlined(
            margin: const EdgeInsets.only(top: 8),
            clipBehavior: Clip.antiAlias,
            color: selected ? theme.colorScheme.secondaryContainer : null,
            child: RadioListTile<UserRole>(
              value: role,
              enabled: enabled,
              title: Text(title),
              subtitle: Text(subtitle),
            ),
          );
        }

        return RadioGroup<UserRole>(
          groupValue: field.value,
          onChanged: (role) {
            field.didChange(role);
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
              if (field.errorText case final error?)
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
