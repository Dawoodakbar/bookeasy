import 'package:material_ui/material_ui.dart';

import '../../api/api_client.dart';
import '../../auth/auth_controller.dart';
import '../../business/business_controllers.dart';
import '../../logic/load_controller.dart';
import '../../widgets/load_view.dart';
import '../../widgets/log_out_button.dart';
import '../../widgets/session_area.dart';
import '../account/account_screen.dart';
import 'owner_shell.dart';
import 'practice_form.dart';

/// Everything an owner sees during one login.
class OwnerArea extends StatelessWidget {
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
  Widget build(BuildContext context) => SessionArea(
    auth: auth,
    client: client,
    session: session,
    create: (client) => OwnerControllers(client)..business.load(),
    dispose: (controllers) => controllers.dispose(),
    home: (controllers) => _OwnerHome(auth: auth, controllers: controllers),
  );
}

class _OwnerHome extends StatefulWidget {
  const _OwnerHome({required this.auth, required this.controllers});

  final AuthController auth;
  final OwnerControllers controllers;

  @override
  State<_OwnerHome> createState() => _OwnerHomeState();
}

class _OwnerHomeState extends State<_OwnerHome> {
  late final _business = widget.controllers.business;
  bool _hadPractice = false;

  @override
  void initState() {
    super.initState();
    _business.addListener(_closePagesOfOldPractice);
  }

  @override
  void dispose() {
    _business.removeListener(_closePagesOfOldPractice);
    super.dispose();
  }

  /// Set up is the first page, so pages of a practice that is gone would hide
  /// it.
  void _closePagesOfOldPractice() {
    final needsSetUp = _business.state is Loaded && _business.value == null;
    if (_business.value != null) _hadPractice = true;
    if (!_hadPractice || !needsSetUp) return;
    _hadPractice = false;
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _business,
    builder: (context, _) => switch (_business.state) {
      Loaded(value: final business?) => OwnerShell(
        auth: widget.auth,
        controllers: widget.controllers,
        business: business,
      ),
      Loaded() => PracticeForm.setUp(
        auth: widget.auth,
        controllers: widget.controllers,
      ),
      _ => Scaffold(
        appBar: AppBar(
          title: const Text('BookEasy'),
          actions: [
            AccountButton(auth: widget.auth),
            LogOutButton(auth: widget.auth, inAppBar: true),
          ],
        ),
        body: LoadView(
          controller: _business,
          builder: (_, _) => const SizedBox.shrink(),
        ),
      ),
    },
  );
}
