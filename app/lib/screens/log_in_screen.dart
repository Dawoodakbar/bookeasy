import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../api/api_exception.dart';
import '../auth/auth_controller.dart';
import '../error_messages.dart';
import '../auth/validators.dart';
import '../widgets/auth_layout.dart';
import '../widgets/form_widgets.dart';
import 'sign_up_screen.dart';

class LogInScreen extends StatefulWidget {
  const LogInScreen({super.key, required this.auth, this.message});

  final AuthController auth;

  /// Shown at first, such as why the user was signed out.
  final String? message;

  @override
  State<LogInScreen> createState() => _LogInScreenState();
}

class _LogInScreenState extends State<LogInScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  late String? _error = widget.message;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  /// Returns whether the user is now signed in.
  Future<bool> _submit() async {
    if (_busy || !_form.currentState!.validate()) return false;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.auth.logIn(
        email: _email.text.trim(),
        password: _password.text,
      );
      TextInput.finishAutofillContext();
      return true;
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = logInErrorMessage(error));
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _openSignUp() => Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => SignUpScreen(auth: widget.auth)),
  );

  @override
  Widget build(BuildContext context) => AuthLayout(
    title: 'Log in',
    subtitle: 'Welcome back to BookEasy.',
    child: Form(
      key: _form,
      child: AutofillGroup(
        onDisposeAction: AutofillContextAction.cancel,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_error case final error?) ...[
              ErrorBanner(error),
              const SizedBox(height: 16),
            ],
            EmailField(
              controller: _email,
              readOnly: _busy,
              validator: validateEmail,
            ),
            const SizedBox(height: 16),
            PasswordField(
              controller: _password,
              readOnly: _busy,
              validator: validateExistingPassword,
              autofillHint: AutofillHints.password,
              onSubmitted: _submit,
            ),
            const SizedBox(height: 24),
            SubmitButton(
              label: 'Log in',
              busyLabel: 'Logging in...',
              busy: _busy,
              onPressed: _submit,
            ),
            const SizedBox(height: 16),
            TextButton(
              onPressed: _busy ? null : _openSignUp,
              child: const Text('New to BookEasy? Create an account'),
            ),
          ],
        ),
      ),
    ),
  );
}
