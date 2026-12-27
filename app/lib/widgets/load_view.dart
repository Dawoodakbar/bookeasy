import 'package:material_ui/material_ui.dart';

import '../api/api_exception.dart';
import '../error_messages.dart';
import '../logic/load_controller.dart';
import 'error_view.dart';
import 'page_widgets.dart';

/// Shows the loading, error and loaded states of a [LoadController].
class LoadView<T> extends StatelessWidget {
  const LoadView({
    super.key,
    required this.controller,
    required this.builder,
    this.gone,
  });

  final LoadController<T> controller;
  final Widget Function(BuildContext context, T value) builder;

  /// Shown instead of Try again when the thing does not exist any more.
  final Widget Function(ApiException error)? gone;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) => switch (controller.state) {
      Loading() => const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: CircularProgressIndicator(semanticsLabel: 'Loading'),
        ),
      ),
      LoadFailed(isGone: true, :final error) when gone != null => PageBody(
        children: [Semantics(liveRegion: true, child: gone!(error))],
      ),
      LoadFailed(:final error) => Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ErrorView(loadError(error), onRetry: controller.load),
        ),
      ),
      Loaded(:final value) => builder(context, value),
    },
  );
}

/// Refreshes, and says so when the old value is still on screen after an error.
/// Trying again is always up to the user.
Future<void> refreshOrExplain(
  BuildContext context,
  LoadController<Object?> controller,
) async {
  await controller.refresh();
  final error = controller.refreshError;
  if (error == null || !context.mounted) return;
  final info = loadError(error);
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: ErrorDetails(
          ErrorInfo(
            '${info.message} What you see may be old.',
            errorNumber: info.errorNumber,
            developerHint: info.developerHint,
          ),
          color: Theme.of(context).colorScheme.onInverseSurface,
        ),
        duration: const Duration(seconds: 10),
        persist: false,
        action: info.wait != null
            ? null
            : SnackBarAction(
                label: 'Try again',
                onPressed: () {
                  if (context.mounted) refreshOrExplain(context, controller);
                },
              ),
      ),
    );
}
