import 'package:material_ui/material_ui.dart';

import '../auth/auth_controller.dart';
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
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      state.message,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    state.storageFailed
                        ? 'Try again, or log in again to continue.'
                        : 'You have not been logged out.',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 24),
                  FilledButton(
                    onPressed: auth.loggingOut ? null : auth.restore,
                    child: const Text('Retry'),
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
