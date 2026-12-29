import 'package:material_ui/material_ui.dart';

import '../../auth/auth_controller.dart';
import '../../auth/validators.dart';
import '../../error_messages.dart';
import '../../models/user.dart';
import '../../widgets/app_page.dart';
import '../../widgets/form_controller.dart';
import '../../widgets/form_widgets.dart';
import '../../widgets/page_widgets.dart';

class DeleteAccountScreen extends StatefulWidget {
  const DeleteAccountScreen({
    super.key,
    required this.auth,
    required this.role,
  });

  final AuthController auth;
  final UserRole role;

  @override
  State<DeleteAccountScreen> createState() => _DeleteAccountScreenState();
}

class _DeleteAccountScreenState extends State<DeleteAccountScreen> {
  final _form = FormController();
  final _password = TextEditingController();

  @override
  void dispose() {
    _form.dispose();
    _password.dispose();
    super.dispose();
  }

  /// Afterwards this page is gone, together with the login.
  Future<void> _delete() => _form.submit(
    () => widget.auth.deleteAccount(_password.text),
    describe: (error) => deleteAccountError(error, widget.role),
  );

  @override
  Widget build(BuildContext context) =>
      ListenableBuilder(listenable: _form, builder: (_, _) => _page());

  Widget _page() => PopScope(
    canPop: !_form.busy,
    child: AppPage(
      title: 'Delete account',
      body: PageBody(
        maxWidth: 560,
        children: [
          HintCard(
            icon: Icons.warning_amber_outlined,
            title: 'This cannot be undone',
            message: switch (widget.role) {
              UserRole.customer =>
                'We erase your name, email and password. Practices keep your '
                    'past appointments without your name.',
              UserRole.owner =>
                'We erase your name, email and password, and the names and '
                    'phone numbers of your guests. Your practice closes: '
                    'services, staff and working hours are removed. Customers '
                    'still see it in their past appointments.',
            },
          ),
          const SizedBox(height: 24),
          Form(
            key: _form.key,
            child: PasswordField(
              field: _form['password'],
              controller: _password,
              readOnly: _form.busy,
              validator: validateExistingPassword,
              autofillHint: AutofillHints.password,
              onSubmitted: _delete,
            ),
          ),
          const SizedBox(height: 24),
          FormErrorBanner(form: _form, onRetry: _delete),
          SubmitButton(
            form: _form,
            label: 'Delete my account',
            busyLabel: 'Deleting...',
            onPressed: _delete,
            isDangerous: true,
          ),
        ],
      ),
    ),
  );
}
