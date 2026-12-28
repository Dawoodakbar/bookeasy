import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../api/api_exception.dart';
import '../auth/auth_controller.dart';
import '../error_messages.dart';
import '../auth/validators.dart';
import '../widgets/auth_layout.dart';
import '../widgets/form_controller.dart';
import '../widgets/form_widgets.dart';
import 'forgot_password_screen.dart';
import 'sign_up_screen.dart';

class LogInScreen extends StatefulWidget {
  const LogInScreen({
    super.key,
    required this.auth,
    this.signedOutBy,
    this.farewell,
  });

  final AuthController auth;

  /// Why the user was signed out, when it was not their choice.
  final ApiException? signedOutBy;

  /// Said instead of the welcome.
  final String? farewell;

  @override
  State<LogInScreen> createState() => _LogInScreenState();
}

class _LogInScreenState extends State<LogInScreen> {
  late final _form = FormController(
    error: switch (widget.signedOutBy) {
      final error? => signedOutError(error),
      null => null,
    },
  );
  final _email = TextEditingController();
  final _password = TextEditingController();

  @override
  void dispose() {
    _form.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final done = await _form.submit(
      () => widget.auth.logIn(
        email: _email.text.trim(),
        password: _password.text,
      ),
      describe: logInError,
    );
    if (!done) return;
    TextInput.finishAutofillContext();
    if (mounted) _form.release();
  }

  /// Sign up gives back an email that already has an account.
  Future<void> _openSignUp() async {
    final email = await Navigator.of(context).push(
      MaterialPageRoute<String>(
        builder: (_) => SignUpScreen(auth: widget.auth),
      ),
    );
    if (email == null || !mounted) return;
    _email.text = email;
    _form['email'].changed();
    _form['password'].focus.requestFocus();
  }

  void _openForgot() => Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) =>
          ForgotPasswordScreen(auth: widget.auth, email: _email.text.trim()),
    ),
  );

  @override
  Widget build(BuildContext context) =>
      ListenableBuilder(listenable: _form, builder: (_, _) => _page());

  Widget _page() => AuthLayout(
    title: 'Log in',
    subtitle: widget.farewell ?? 'Welcome back to BookEasy.',
    child: Form(
      key: _form.key,
      child: AutofillGroup(
        onDisposeAction: AutofillContextAction.cancel,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            EmailField(
              field: _form['email'],
              controller: _email,
              readOnly: _form.busy,
              validator: validateEmail,
            ),
            const SizedBox(height: 16),
            PasswordField(
              field: _form['password'],
              controller: _password,
              readOnly: _form.busy,
              validator: validateExistingPassword,
              autofillHint: AutofillHints.password,
              onSubmitted: _submit,
            ),
            const SizedBox(height: 24),
            FormErrorBanner(form: _form, onRetry: _submit),
            SubmitButton(
              form: _form,
              label: 'Log in',
              busyLabel: 'Logging in...',
              onPressed: _submit,
            ),
            const SizedBox(height: 16),
            TextButton(
              onPressed: _form.busy ? null : _openForgot,
              child: const Text('Forgot your password?'),
            ),
            TextButton(
              onPressed: _form.busy ? null : _openSignUp,
              child: const Text('New to BookEasy? Create an account'),
            ),
          ],
        ),
      ),
    ),
  );
}
