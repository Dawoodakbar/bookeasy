import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../api/api_exception.dart';
import '../auth/auth_controller.dart';
import '../error_messages.dart';
import '../auth/validators.dart';
import '../models/user.dart';
import '../widgets/auth_layout.dart';
import '../widgets/form_widgets.dart';
import '../widgets/role_picker.dart';

class SignUpScreen extends StatefulWidget {
  const SignUpScreen({super.key, required this.auth});

  final AuthController auth;

  @override
  State<SignUpScreen> createState() => _SignUpScreenState();
}

class _SignUpScreenState extends State<SignUpScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  UserRole? _role;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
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
      await widget.auth.signUp(
        name: _name.text.trim(),
        email: _email.text.trim(),
        password: _password.text,
        role: _role!,
      );
      TextInput.finishAutofillContext();
      // The home screen has replaced the log in screen underneath this one.
      if (mounted) Navigator.of(context).pop();
      return true;
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = signUpErrorMessage(error));
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    // Leaving mid-request would hide whether the account was created.
    canPop: !_busy,
    child: AuthLayout(
      title: 'Create your account',
      subtitle: 'It only takes a minute.',
      child: Form(
        key: _form,
        child: AutofillGroup(
          onDisposeAction: AutofillContextAction.cancel,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              RolePicker(enabled: !_busy, onChanged: (role) => _role = role),
              const SizedBox(height: 24),
              TextFormField(
                controller: _name,
                readOnly: _busy,
                validator: validateName,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.name],
                decoration: const InputDecoration(labelText: 'Name'),
              ),
              const SizedBox(height: 16),
              EmailField(
                controller: _email,
                readOnly: _busy,
                validator: validateEmail,
              ),
              const SizedBox(height: 16),
              PasswordField(
                controller: _password,
                readOnly: _busy,
                validator: validateNewPassword,
                autofillHint: AutofillHints.newPassword,
                helperText: 'At least $minPasswordLength characters',
                onSubmitted: _submit,
              ),
              const SizedBox(height: 24),
              // Next to the button, so it is visible on a short phone screen.
              if (_error case final error?) ...[
                ErrorBanner(error),
                const SizedBox(height: 16),
              ],
              SubmitButton(
                label: 'Create account',
                busyLabel: 'Creating account...',
                busy: _busy,
                onPressed: _submit,
              ),
              const SizedBox(height: 16),
              TextButton(
                onPressed: _busy ? null : () => Navigator.of(context).pop(),
                child: const Text('Already have an account? Log in'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
