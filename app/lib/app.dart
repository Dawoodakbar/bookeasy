import 'package:material_ui/material_ui.dart';

import 'api/api_client.dart';
import 'auth/auth_controller.dart';
import 'booking/customer_data.dart';
import 'models/user.dart';
import 'screens/customer/find_dentist_screen.dart';
import 'screens/log_in_screen.dart';
import 'screens/owner/owner_area.dart';
import 'screens/restore_screens.dart';
import 'theme.dart';
import 'widgets/glass.dart';
import 'widgets/session_area.dart';

class BookEasyApp extends StatefulWidget {
  const BookEasyApp({
    super.key,
    required this.auth,
    required this.client,
    this.now = DateTime.now,
  });

  final AuthController auth;
  final ApiClient client;
  final DateTime Function() now;

  @override
  State<BookEasyApp> createState() => _BookEasyAppState();
}

class _BookEasyAppState extends State<BookEasyApp> {
  final _observers = glassObservers();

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
    navigatorObservers: _observers,
    home: ListenableBuilder(
      listenable: widget.auth,
      builder: (context, _) => switch (widget.auth.state) {
        AuthRestoring() => const RestoringScreen(),
        final AuthRestoreFailed state => RestoreFailedScreen(
          auth: widget.auth,
          state: state,
        ),
        AuthSignedOut(:final reason, :final farewell) => LogInScreen(
          auth: widget.auth,
          signedOutBy: reason,
          farewell: farewell,
        ),
        final AuthSignedIn state => switch (state.user.role) {
          // The keys give every login its own area with its own data.
          UserRole.customer => SessionArea(
            key: ObjectKey(state.id),
            auth: widget.auth,
            client: widget.client,
            session: state,
            create: (client) => CustomerData(
              client,
              now: widget.now,
              isEmailConfirmed: () => widget.auth.user?.emailConfirmed ?? false,
            ),
            home: (customer) => FindDentistScreen(
              auth: widget.auth,
              customer: customer,
              userName: state.user.name,
            ),
          ),
          UserRole.owner => OwnerArea(
            key: ObjectKey(state.id),
            auth: widget.auth,
            client: widget.client,
            session: state,
          ),
        },
      },
    ),
  );
}
