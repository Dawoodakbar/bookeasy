import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../api/session_client.dart';
import '../auth/auth_controller.dart';
import '../error_messages.dart';

/// Everything a user sees during one login. It has its own navigator and
/// messages, so all pages, dialogs and data go away with the session.
///
/// [D] is the data that lives as long as the login.
class SessionArea<D> extends StatefulWidget {
  const SessionArea({
    super.key,
    required this.auth,
    required this.client,
    required this.session,
    required this.create,
    this.dispose,
    required this.home,
  });

  final AuthController auth;
  final ApiClient client;
  final AuthSignedIn session;
  final D Function(SessionClient client) create;
  final void Function(D data)? dispose;
  final Widget Function(D data) home;

  @override
  State<SessionArea<D>> createState() => _SessionAreaState<D>();
}

class _SessionAreaState<D> extends State<SessionArea<D>> {
  final _navigator = GlobalKey<NavigatorState>();
  final _messenger = GlobalKey<ScaffoldMessengerState>();
  late final D _data;

  @override
  void initState() {
    super.initState();
    final SessionArea(:auth, :client, :session) = widget;
    _data = widget.create(
      SessionClient(
        client,
        token: session.token,
        onError: (error) => auth.onSessionError(session, error),
      ),
    );
    if (!session.savedOnDevice) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _messenger.currentState?.showSnackBar(
          const SnackBar(
            content: Text(loginNotSavedMessage),
            duration: Duration(seconds: 10),
          ),
        ),
      );
    }
  }

  @override
  void dispose() {
    widget.dispose?.call(_data);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ScaffoldMessenger(
    key: _messenger,
    child: NavigatorPopHandler(
      onPopWithResult: (_) => _navigator.currentState?.maybePop(),
      child: Navigator(
        key: _navigator,
        onGenerateRoute: (_) =>
            MaterialPageRoute<void>(builder: (_) => widget.home(_data)),
      ),
    ),
  );
}
