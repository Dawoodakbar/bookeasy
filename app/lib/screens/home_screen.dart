import 'package:material_ui/material_ui.dart';

import '../auth/auth_controller.dart';
import '../error_messages.dart';
import '../widgets/log_out_button.dart';

/// The customer home. A placeholder until the booking features are built.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, required this.auth, required this.state});

  final AuthController auth;
  final AuthSignedIn state;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('BookEasy'),
        actions: [
          LogOutButton(auth: auth, inAppBar: true),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      'Hello, ${state.user.name}',
                      style: theme.textTheme.headlineMedium,
                    ),
                  ),
                  const SizedBox(height: 24),
                  Card.outlined(
                    margin: EdgeInsets.zero,
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            Icons.person_outline,
                            color: theme.colorScheme.primary,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            'Customer account',
                            style: theme.textTheme.titleMedium,
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            'Booking is not available yet. In a later version you '
                            'will be able to book, reschedule and cancel dental '
                            'appointments here.',
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (!state.savedOnDevice) ...[
                    const SizedBox(height: 16),
                    const Text(loginNotSavedMessage),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
