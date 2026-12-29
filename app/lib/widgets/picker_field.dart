import 'package:material_ui/material_ui.dart';

/// Looks like a text field, but opens a picker when pressed.
class PickerField extends StatelessWidget {
  const PickerField({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    required this.onPressed,
    this.errorText,
    this.helperText,
    this.focusNode,
  });

  final String label;

  /// Null while nothing is chosen.
  final String? value;
  final IconData icon;
  final VoidCallback onPressed;
  final String? errorText;
  final String? helperText;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      button: true,
      child: InkWell(
        onTap: onPressed,
        focusNode: focusNode,
        borderRadius: BorderRadius.circular(16),
        child: InputDecorator(
          isEmpty: value == null,
          decoration: InputDecoration(
            labelText: label,
            errorText: errorText,
            errorMaxLines: 3,
            helperText: helperText,
            helperMaxLines: 3,
            suffixIcon: Icon(icon),
          ),
          child: value == null ? null : Text(value!),
        ),
      ),
    ),
  );
}
