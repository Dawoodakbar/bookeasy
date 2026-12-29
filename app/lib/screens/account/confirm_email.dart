import 'package:material_ui/material_ui.dart';

import '../../auth/auth_controller.dart';
import '../../auth/validators.dart';
import '../../error_messages.dart';
import '../../models/user.dart';
import '../../widgets/app_page.dart';
import '../../widgets/form_controller.dart';
import '../../widgets/form_widgets.dart';
import '../../widgets/page_widgets.dart';

/// Asks to confirm the email, and is nothing when that is done.
class ConfirmEmailCard extends StatelessWidget {
  const ConfirmEmailCard({super.key, required this.auth});

  final AuthController auth;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: auth,
    builder: (context, _) => switch (auth.user) {
      User(emailConfirmed: false, :final role) => Padding(
        padding: const EdgeInsets.only(bottom: 24),
        child: HintCard(
          icon: Icons.mark_email_unread_outlined,
          title: 'Confirm your email',
          message: switch (role) {
            UserRole.customer =>
              'We sent you a code. Once you have typed it here, we can remind '
                  'you of appointments and tell you when a practice changes '
                  'one.',
            UserRole.owner =>
              'We sent you a code. Typing it here shows that this address is '
                  'really yours.',
          },
          actionLabel: 'Enter the code',
          onAction: () => Navigator.push(
            context,
            MaterialPageRoute<void>(
              builder: (_) => ConfirmEmailScreen(auth: auth),
            ),
          ),
        ),
      ),
      _ => const SizedBox.shrink(),
    },
  );
}

class ConfirmEmailScreen extends StatefulWidget {
  const ConfirmEmailScreen({super.key, required this.auth});

  final AuthController auth;

  @override
  State<ConfirmEmailScreen> createState() => _ConfirmEmailScreenState();
}

class _ConfirmEmailScreenState extends State<ConfirmEmailScreen> {
  final _form = FormController();
  final _newCode = FormController();
  final _code = TextEditingController();
  late final _email = widget.auth.user?.email ?? 'your address';

  @override
  void dispose() {
    _form.dispose();
    _newCode.dispose();
    _code.dispose();
    super.dispose();
  }

  void _say(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  Future<void> _confirm() async {
    final done = await _form.submit(
      () => widget.auth.confirmEmail(cleanEmailCode(_code.text)),
      describe: confirmEmailError,
    );
    if (!done || !mounted) return;
    _say('Your email is confirmed.');
    Navigator.pop(context);
  }

  Future<void> _sendNew() async {
    final done = await _newCode.submit(
      widget.auth.sendEmailCode,
      describe: emailCodeError,
    );
    if (!done || !mounted) return;
    _newCode.release();
    _say('A new code is on its way.');
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_form, _newCode]),
    builder: (_, _) => _page(),
  );

  Widget _page() => AppPage(
    title: 'Confirm your email',
    body: PageBody(
      maxWidth: 560,
      children: [
        Text(
          'Type the $emailCodeLength digits from the email we sent to $_email. '
          '$codeHelpMessage',
        ),
        const SizedBox(height: 24),
        Form(
          key: _form.key,
          child: CodeField(
            field: _form['code'],
            controller: _code,
            readOnly: _form.busy,
            action: TextInputAction.done,
            onSubmitted: _confirm,
          ),
        ),
        const SizedBox(height: 16),
        FormErrorBanner(form: _form, onRetry: _confirm),
        SubmitButton(
          form: _form,
          label: 'Confirm',
          busyLabel: 'Confirming...',
          onPressed: _confirm,
        ),
        const SizedBox(height: 32),
        Form(
          key: _newCode.key,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FormErrorBanner(form: _newCode, onRetry: _sendNew),
              SubmitButton(
                form: _newCode,
                label: 'Send a new code',
                busyLabel: 'Sending...',
                onPressed: _sendNew,
                isMain: false,
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        const Text(
          'Is this address wrong? Then delete this account on the page Your '
          'account, and sign up again with the right one.',
        ),
      ],
    ),
  );
}
