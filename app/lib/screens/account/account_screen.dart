import 'package:material_ui/material_ui.dart';

import '../../auth/auth_controller.dart';
import '../../error_messages.dart';
import '../../models/user.dart';
import '../../widgets/app_page.dart';
import '../../widgets/dialogs.dart';
import '../../widgets/glass.dart';
import '../../widgets/page_widgets.dart';
import 'confirm_email.dart';
import 'delete_account_screen.dart';

/// Opens the account page from the bar at the top.
class AccountButton extends StatelessWidget {
  const AccountButton({super.key, required this.auth, this.enabled = true});

  final AuthController auth;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    const label = 'Your account';
    final onPressed = enabled
        ? () => Navigator.push(
            context,
            MaterialPageRoute<void>(builder: (_) => AccountScreen(auth: auth)),
          )
        : null;
    if (hasGlass) {
      return GlassIconButton(
        symbol: 'person',
        label: label,
        onPressed: onPressed,
      );
    }
    return IconButton(
      tooltip: label,
      icon: const Icon(Icons.account_circle_outlined),
      onPressed: onPressed,
    );
  }
}

class AccountScreen extends StatelessWidget {
  const AccountScreen({super.key, required this.auth});

  final AuthController auth;

  Future<void> _logOutEverywhere(BuildContext context) => confirmRemove(
    context,
    title: 'Log out everywhere?',
    message:
        'This logs you out on every phone and computer, also on this one. '
        'Your appointments stay as they are.',
    remove: auth.logOutEverywhere,
    describe: logOutEverywhereError,
    removeLabel: 'Log out everywhere',
    busyLabel: 'Logging out...',
  );

  @override
  Widget build(BuildContext context) => AppPage(
    title: 'Your account',
    body: ListenableBuilder(
      listenable: auth,
      builder: (context, _) => switch (auth.user) {
        final user? => PageBody(children: _content(context, user)),
        null => const SizedBox.shrink(),
      },
    ),
  );

  List<Widget> _content(BuildContext context, User user) => [
    DetailsList([
      ('Name', user.name),
      ('Email', user.email),
      if (user.emailConfirmed) ('Email confirmed', 'Yes'),
    ]),
    const SizedBox(height: 16),
    ConfirmEmailCard(auth: auth),
    OutlinedButton.icon(
      onPressed: () => _logOutEverywhere(context),
      icon: const Icon(Icons.devices_outlined),
      label: const Text('Log out everywhere'),
    ),
    const SizedBox(height: 8),
    const Text(
      'Use this when you have lost a phone, or forgot to log out on '
      'somebody else\'s computer.',
    ),
    const SizedBox(height: 32),
    TextButton.icon(
      style: TextButton.styleFrom(
        foregroundColor: Theme.of(context).colorScheme.error,
      ),
      onPressed: () => Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) => DeleteAccountScreen(auth: auth, role: user.role),
        ),
      ),
      icon: const Icon(Icons.delete_outline),
      label: const Text('Delete account'),
    ),
  ];
}
