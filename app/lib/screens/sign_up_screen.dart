import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/auth_controller.dart';
import '../error_messages.dart';
import '../auth/validators.dart';
import '../models/user.dart';
import '../widgets/auth_layout.dart';
import '../widgets/form_controller.dart';
import '../widgets/form_widgets.dart';
import '../widgets/role_picker.dart';

/// Closes with an email that already has an account, to log in with.
class SignUpScreen extends StatefulWidget {
  const SignUpScreen({super.key, required this.auth});

  final AuthController auth;

  @override
  State<SignUpScreen> createState() => _SignUpScreenState();
}

class _SignUpScreenState extends State<SignUpScreen> {
  final _form = FormController();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  UserRole? _role;

  /// The emails of tries that may have made an account without telling us.
  final _maybeCreated = <String>{};

  @override
  void dispose() {
    _form.dispose();
    _name.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final email = _email.text.trim();
    // The server treats capitals in an email as the same.
    final sameEmail = email.toLowerCase();
    final done = await _form.submit(
      () => widget.auth.signUp(
        name: _name.text.trim(),
        email: email,
        password: _password.text,
        role: _role!,
      ),
      describe: (error) {
        if (error.isUncertain) _maybeCreated.add(sameEmail);
        return signUpError(
          error,
          triedBefore: _maybeCreated.contains(sameEmail),
        );
      },
    );
    if (!done) return;
    TextInput.finishAutofillContext();
    // The home screen has replaced the log in screen underneath this one.
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) =>
      ListenableBuilder(listenable: _form, builder: (_, _) => _page());

  Widget _page() => PopScope(
    // Leaving mid-request would hide whether the account was created.
    canPop: !_form.busy,
    child: AuthLayout(
      title: 'Create your account',
      subtitle: 'It only takes a minute.',
      child: Form(
        key: _form.key,
        child: AutofillGroup(
          onDisposeAction: AutofillContextAction.cancel,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              RolePicker(
                field: _form['role'],
                enabled: !_form.busy,
                onChanged: (role) => _role = role,
              ),
              const SizedBox(height: 24),
              TextFormField(
                key: _form['name'].key,
                controller: _name,
                focusNode: _form['name'].focus,
                readOnly: _form.busy,
                validator: _form['name'].check(validateName),
                onChanged: _form['name'].changed,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.name],
                decoration: const InputDecoration(
                  labelText: 'Name',
                  errorMaxLines: 3,
                ),
              ),
              const SizedBox(height: 16),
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
                validator: validateNewPassword,
                autofillHint: AutofillHints.newPassword,
                helperText: 'At least $minPasswordLength characters',
                onSubmitted: _submit,
              ),
              const SizedBox(height: 24),
              // Next to the button, so it is visible on a short phone screen.
              FormErrorBanner(
                form: _form,
                onRetry: _submit,
                steps: {
                  NextStep.logIn: () =>
                      Navigator.of(context).pop(_email.text.trim()),
                },
              ),
              SubmitButton(
                form: _form,
                label: 'Create account',
                busyLabel: 'Creating account...',
                onPressed: _submit,
              ),
              const SizedBox(height: 16),
              TextButton(
                onPressed: _form.busy
                    ? null
                    : () => Navigator.of(context).pop(),
                child: const Text('Already have an account? Log in'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
