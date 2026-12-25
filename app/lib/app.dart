import 'package:material_ui/material_ui.dart';

import 'api/api_client.dart';
import 'auth/auth_controller.dart';
import 'models/user.dart';
import 'screens/home_screen.dart';
import 'screens/log_in_screen.dart';
import 'screens/owner/owner_area.dart';
import 'screens/restore_screens.dart';
import 'theme.dart';

class BookEasyApp extends StatefulWidget {
  const BookEasyApp({super.key, required this.auth, required this.client});

  final AuthController auth;
  final ApiClient client;

  @override
  State<BookEasyApp> createState() => _BookEasyAppState();
}

class _BookEasyAppState extends State<BookEasyApp> {
  @override
  void initState() {
    super.initState();
    widget.auth.restore();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'BookEasy',
    debugShowCheckedModeBanner: false,
    theme: buildTheme(),
    home: ListenableBuilder(
      listenable: widget.auth,
      builder: (context, _) => switch (widget.auth.state) {
        AuthRestoring() => const RestoringScreen(),
        final AuthRestoreFailed state => RestoreFailedScreen(
          auth: widget.auth,
          state: state,
        ),
        AuthSignedOut(:final message) => LogInScreen(
          auth: widget.auth,
          message: message,
        ),
        final AuthSignedIn state => switch (state.user.role) {
          UserRole.customer => HomeScreen(auth: widget.auth, state: state),
          // The key gives every login its own owner area with its own data.
          UserRole.owner => OwnerArea(
            key: ObjectKey(state),
            auth: widget.auth,
            client: widget.client,
            session: state,
          ),
        },
      },
    ),
  );
}
