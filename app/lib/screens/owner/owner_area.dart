import 'package:material_ui/material_ui.dart';

import '../../api/api_client.dart';
import '../../api/business_api.dart';
import '../../api/session_client.dart';
import '../../auth/auth_controller.dart';
import '../../business/business_controllers.dart';
import '../../error_messages.dart';
import '../../logic/load_controller.dart';
import '../../widgets/load_view.dart';
import '../../widgets/log_out_button.dart';
import 'owner_shell.dart';
import 'practice_form.dart';

/// Everything an owner sees during one login. It has its own navigator and
/// messages, so all its pages, dialogs and data go away with the session.
class OwnerArea extends StatefulWidget {
  const OwnerArea({
    super.key,
    required this.auth,
    required this.client,
    required this.session,
  });

  final AuthController auth;
  final ApiClient client;
  final AuthSignedIn session;

  @override
  State<OwnerArea> createState() => _OwnerAreaState();
}

class _OwnerAreaState extends State<OwnerArea> {
  final _navigator = GlobalKey<NavigatorState>();
  final _messenger = GlobalKey<ScaffoldMessengerState>();
  late final OwnerControllers _controllers;

  @override
  void initState() {
    super.initState();
    final OwnerArea(:auth, :client, :session) = widget;
    _controllers = OwnerControllers(
      BusinessApi(
        SessionClient(
          client,
          token: session.token,
          onUnauthorized: () => auth.expireSession(session),
        ),
      ),
    );
    _controllers.business.load();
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
    _controllers.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ScaffoldMessenger(
    key: _messenger,
    child: NavigatorPopHandler(
      onPopWithResult: (_) => _navigator.currentState?.maybePop(),
      child: Navigator(
        key: _navigator,
        onGenerateRoute: (_) => MaterialPageRoute<void>(
          builder: (_) =>
              _OwnerHome(auth: widget.auth, controllers: _controllers),
        ),
      ),
    ),
  );
}

class _OwnerHome extends StatelessWidget {
  const _OwnerHome({required this.auth, required this.controllers});

  final AuthController auth;
  final OwnerControllers controllers;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controllers.business,
    builder: (context, _) => switch (controllers.business.state) {
      Loaded(value: final business?) => OwnerShell(
        auth: auth,
        controllers: controllers,
        business: business,
      ),
      Loaded() => PracticeForm.setUp(auth: auth, controllers: controllers),
      _ => Scaffold(
        appBar: AppBar(
          title: const Text('BookEasy'),
          actions: [LogOutButton(auth: auth, inAppBar: true)],
        ),
        body: LoadView(
          controller: controllers.business,
          builder: (_, _) => const SizedBox.shrink(),
        ),
      ),
    },
  );
}
