import 'package:material_ui/material_ui.dart';

import '../logic/load_controller.dart';
import 'load_view.dart';

/// Loads a page's data again when people come back to it, from another page or
/// from another app.
mixin RefreshOnReturn<W extends StatefulWidget> on State<W> {
  LoadController<Object?> get shown;

  late final AppLifecycleListener _lifecycle;
  ModalRoute<Object?>? _route;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: update);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of(context);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> refresh() => refreshOrExplain(context, shown);

  /// Refreshes without being asked. It leaves an error page alone, and
  /// explains only the first of several failures.
  Future<void> update() async {
    final appState = WidgetsBinding.instance.lifecycleState;
    final inFront = appState == null || appState == AppLifecycleState.resumed;
    final isVisible = _route?.isCurrent ?? false;
    if (!mounted || !inFront || !isVisible || shown.value == null) return;
    if (shown.refreshError == null) return refresh();
    if (await shown.refresh() && mounted) {
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
    }
  }

  /// Opens [page] on top, and updates this one afterwards.
  Future<T?> open<T>(Widget page) async {
    final result = await Navigator.push(
      context,
      MaterialPageRoute<T>(builder: (_) => page),
    );
    await update();
    return result;
  }
}
