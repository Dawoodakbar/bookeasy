import 'package:material_ui/material_ui.dart';

import '../auth/validators.dart';
import '../error_messages.dart';
import 'error_view.dart';
import 'form_controller.dart';

/// The message for the whole form, and nothing when there is none. A new
/// message scrolls into view, because it may be behind the keyboard.
class FormErrorBanner extends StatefulWidget {
  const FormErrorBanner({
    super.key,
    required this.form,
    required this.onRetry,
    this.steps = const {},
  });

  final FormController form;
  final VoidCallback onRetry;

  /// How to get to the pages that solve some errors.
  final Map<NextStep, VoidCallback> steps;

  @override
  State<FormErrorBanner> createState() => _FormErrorBannerState();
}

class _FormErrorBannerState extends State<FormErrorBanner>
    with WidgetsBindingObserver {
  ErrorInfo? _shown;
  DateTime _shownAt = DateTime(0);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _showNew();
  }

  @override
  void didUpdateWidget(FormErrorBanner oldWidget) {
    super.didUpdateWidget(oldWidget);
    _showNew();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _showNew() {
    final error = widget.form.error;
    if (identical(error, _shown)) return;
    _shown = error;
    _shownAt = DateTime.now();
    _scrollIntoView();
  }

  /// The keyboard closes while sending and opens again after an error.
  @override
  void didChangeMetrics() {
    final age = DateTime.now().difference(_shownAt);
    if (age < const Duration(seconds: 1)) _scrollIntoView();
  }

  Future<void> _scrollIntoView() async {
    final error = _shown;
    if (error == null || widget.form.marksFields) return;
    // The field that gets the focus back scrolls to itself first.
    for (var frame = 0; frame < 3; frame++) {
      await WidgetsBinding.instance.endOfFrame;
    }
    if (mounted && identical(error, _shown)) scrollToShow(context);
  }

  @override
  Widget build(BuildContext context) {
    final FormErrorBanner(:form, :onRetry, :steps) = widget;
    final error = form.error;
    if (error == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: ErrorBanner(
        error,
        waitIsOver: form.waitIsOver,
        actions: [
          if (error.canRetry) ('Try again', onRetry),
          if (error.next case final next?)
            if (steps[next] case final onPressed?) (next.label, onPressed),
        ],
      ),
    );
  }
}

/// Shows a spinner while the form is sent, and a countdown while the server
/// wants no new tries. It ignores taps during both.
class SubmitButton extends StatelessWidget {
  const SubmitButton({
    super.key,
    required this.form,
    required this.label,
    required this.busyLabel,
    required this.onPressed,
    this.isMain = true,
    this.isDangerous = false,
  });

  final FormController form;
  final String label;
  final String busyLabel;
  final VoidCallback onPressed;

  /// Whether this is what the page is for.
  final bool isMain;
  final bool isDangerous;

  @override
  Widget build(BuildContext context) {
    final seconds = form.secondsToWait;
    final onTap = form.busy || seconds > 0 ? null : onPressed;
    final child = form.busy
        ? Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: 12),
              Flexible(child: Text(busyLabel)),
            ],
          )
        : seconds > 0
        ? WaitLabel(label, seconds: seconds)
        : Text(label);
    if (!isMain) return OutlinedButton(onPressed: onTap, child: child);
    final colors = Theme.of(context).colorScheme;
    return FilledButton(
      style: isDangerous
          ? FilledButton.styleFrom(
              backgroundColor: colors.error,
              foregroundColor: colors.onError,
            )
          : null,
      onPressed: onTap,
      child: child,
    );
  }
}

/// For the digits from an email.
class CodeField extends StatelessWidget {
  const CodeField({
    super.key,
    required this.field,
    required this.controller,
    required this.readOnly,
    required this.action,
    this.onSubmitted,
  });

  final FieldHandle field;
  final TextEditingController controller;
  final bool readOnly;
  final TextInputAction action;

  /// Runs on the Enter key.
  final VoidCallback? onSubmitted;

  @override
  Widget build(BuildContext context) => TextFormField(
    key: field.key,
    controller: controller,
    focusNode: field.focus,
    readOnly: readOnly,
    validator: field.check(validateEmailCode),
    onChanged: field.changed,
    onFieldSubmitted: (_) => onSubmitted?.call(),
    keyboardType: TextInputType.number,
    textInputAction: action,
    autocorrect: false,
    enableSuggestions: false,
    autofillHints: const [AutofillHints.oneTimeCode],
    decoration: const InputDecoration(
      labelText: 'Code from the email',
      errorMaxLines: 3,
    ),
  );
}

class EmailField extends StatelessWidget {
  const EmailField({
    super.key,
    required this.field,
    required this.controller,
    required this.readOnly,
    required this.validator,
    this.onSubmitted,
  });

  final FieldHandle field;
  final TextEditingController controller;
  final bool readOnly;
  final FormFieldValidator<String> validator;

  /// Runs on the Enter key. Without it, Enter goes to the next field.
  final VoidCallback? onSubmitted;

  @override
  Widget build(BuildContext context) => TextFormField(
    key: field.key,
    controller: controller,
    focusNode: field.focus,
    readOnly: readOnly,
    validator: field.check(validator),
    onChanged: field.changed,
    onFieldSubmitted: onSubmitted == null ? null : (_) => onSubmitted!(),
    keyboardType: TextInputType.emailAddress,
    textInputAction: onSubmitted == null
        ? TextInputAction.next
        : TextInputAction.done,
    autocorrect: false,
    autofillHints: const [AutofillHints.username, AutofillHints.email],
    decoration: const InputDecoration(labelText: 'Email', errorMaxLines: 3),
  );
}

class PasswordField extends StatefulWidget {
  const PasswordField({
    super.key,
    required this.field,
    required this.controller,
    required this.readOnly,
    required this.validator,
    required this.autofillHint,
    required this.onSubmitted,
    this.helperText,
    this.label = 'Password',
  });

  final FieldHandle field;
  final TextEditingController controller;
  final bool readOnly;
  final FormFieldValidator<String> validator;
  final String autofillHint;

  /// Runs on the Enter key.
  final VoidCallback onSubmitted;
  final String? helperText;
  final String label;

  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<PasswordField> {
  bool _hidden = true;

  @override
  Widget build(BuildContext context) => TextFormField(
    key: widget.field.key,
    controller: widget.controller,
    focusNode: widget.field.focus,
    readOnly: widget.readOnly,
    validator: widget.field.check(widget.validator),
    onChanged: widget.field.changed,
    obscureText: _hidden,
    autocorrect: false,
    enableSuggestions: false,
    textInputAction: TextInputAction.done,
    autofillHints: [widget.autofillHint],
    onFieldSubmitted: (_) => widget.onSubmitted(),
    decoration: InputDecoration(
      labelText: widget.label,
      helperText: widget.helperText,
      errorMaxLines: 3,
      suffixIcon: IconButton(
        tooltip: _hidden ? 'Show password' : 'Hide password',
        icon: Icon(
          _hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined,
        ),
        onPressed: () => setState(() => _hidden = !_hidden),
      ),
    ),
  );
}
