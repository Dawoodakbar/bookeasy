import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/auth_controller.dart';
import '../auth/validators.dart';
import '../error_messages.dart';
import '../widgets/auth_layout.dart';
import '../widgets/form_controller.dart';
import '../widgets/form_widgets.dart';

/// Step 1: ask for a code.
class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({
    super.key,
    required this.auth,
    required this.email,
  });

  final AuthController auth;

  /// What was typed on the log in page.
  final String email;

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  final _form = FormController();
  late final _email = TextEditingController(text: widget.email);

  @override
  void dispose() {
    _form.dispose();
    _email.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final email = _email.text.trim();
    final done = await _form.submit(
      () => widget.auth.forgotPassword(email),
      describe: forgotPasswordError,
    );
    if (!done || !mounted) return;
    _form.release();
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => ResetPasswordScreen(auth: widget.auth, email: email),
      ),
    );
  }

  @override
  Widget build(BuildContext context) =>
      ListenableBuilder(listenable: _form, builder: (_, _) => _page());

  Widget _page() => AuthLayout(
    title: 'Forgot your password?',
    subtitle: 'We can email you a code to choose a new one.',
    child: Form(
      key: _form.key,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          EmailField(
            field: _form['email'],
            controller: _email,
            readOnly: _form.busy,
            validator: validateEmail,
            onSubmitted: _send,
          ),
          const SizedBox(height: 24),
          FormErrorBanner(form: _form, onRetry: _send),
          SubmitButton(
            form: _form,
            label: 'Send code',
            busyLabel: 'Sending...',
            onPressed: _send,
          ),
          const SizedBox(height: 16),
          TextButton(
            onPressed: _form.busy ? null : () => Navigator.pop(context),
            child: const Text('Back to log in'),
          ),
        ],
      ),
    ),
  );
}

/// Step 2: type the code and a new password. It logs in as well.
class ResetPasswordScreen extends StatefulWidget {
  const ResetPasswordScreen({
    super.key,
    required this.auth,
    required this.email,
  });

  final AuthController auth;
  final String email;

  @override
  State<ResetPasswordScreen> createState() => _ResetPasswordScreenState();
}

class _ResetPasswordScreenState extends State<ResetPasswordScreen> {
  final _form = FormController();
  final _code = TextEditingController();
  final _password = TextEditingController();

  @override
  void dispose() {
    _form.dispose();
    _code.dispose();
    _password.dispose();
    super.dispose();
  }

  void _backToLogIn() => Navigator.popUntil(context, (route) => route.isFirst);

  Future<void> _save() async {
    final done = await _form.submit(
      () => widget.auth.resetPassword(
        email: widget.email,
        code: cleanEmailCode(_code.text),
        password: _password.text,
      ),
      describe: resetPasswordError,
    );
    if (!done) return;
    TextInput.finishAutofillContext();
    // The home screen has replaced the log in screen underneath.
    if (mounted) _backToLogIn();
  }

  @override
  Widget build(BuildContext context) =>
      ListenableBuilder(listenable: _form, builder: (_, _) => _page());

  Widget _page() => PopScope(
    canPop: !_form.busy,
    child: AuthLayout(
      title: 'Choose a new password',
      // Never says whether there is an account.
      subtitle:
          'If ${widget.email} has an account, a code is on its way to it. '
          '$codeHelpMessage',
      child: Form(
        key: _form.key,
        child: AutofillGroup(
          onDisposeAction: AutofillContextAction.cancel,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              CodeField(
                field: _form['code'],
                controller: _code,
                readOnly: _form.busy,
                action: TextInputAction.next,
              ),
              const SizedBox(height: 16),
              PasswordField(
                field: _form['password'],
                controller: _password,
                readOnly: _form.busy,
                validator: validateNewPassword,
                autofillHint: AutofillHints.newPassword,
                label: 'New password',
                helperText:
                    'At least $minPasswordLength characters. You will be '
                    'logged out on other devices.',
                onSubmitted: _save,
              ),
              const SizedBox(height: 24),
              FormErrorBanner(
                form: _form,
                onRetry: _save,
                steps: {NextStep.logIn: _backToLogIn},
              ),
              SubmitButton(
                form: _form,
                label: 'Save and log in',
                busyLabel: 'Saving...',
                onPressed: _save,
              ),
              const SizedBox(height: 16),
              TextButton(
                onPressed: _form.busy ? null : () => Navigator.pop(context),
                child: const Text('No email? Check the address or send again'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
