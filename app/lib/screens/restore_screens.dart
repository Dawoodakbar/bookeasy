import 'package:material_ui/material_ui.dart';

import '../auth/auth_controller.dart';
import '../error_messages.dart';
import '../widgets/error_view.dart';
import '../widgets/log_out_button.dart';

class RestoringScreen extends StatelessWidget {
  const RestoringScreen({super.key});

  @override
  Widget build(BuildContext context) => const Scaffold(
    body: Center(
      child: CircularProgressIndicator(semanticsLabel: 'Loading BookEasy'),
    ),
  );
}

class RestoreFailedScreen extends StatelessWidget {
  const RestoreFailedScreen({
    super.key,
    required this.auth,
    required this.state,
  });

  final AuthController auth;
  final AuthRestoreFailed state;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Column(
                children: [
                  Icon(
                    Icons.cloud_off_outlined,
                    size: 48,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(height: 16),
                  ErrorView(
                    restoreError(state.error),
                    note: state.storageFailed
                        ? 'Try again, or log in again to continue.'
                        : 'You have not been logged out.',
                    onRetry: auth.loggingOut ? null : auth.restore,
                  ),
                  const SizedBox(height: 8),
                  LogOutButton(
                    auth: auth,
                    label: state.storageFailed ? 'Log in again' : 'Log out',
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
