import 'package:material_ui/material_ui.dart';

import '../logic/load_controller.dart';

/// Shows the loading, error and loaded states of a [LoadController].
class LoadView<T> extends StatelessWidget {
  const LoadView({super.key, required this.controller, required this.builder});

  final LoadController<T> controller;
  final Widget Function(BuildContext context, T value) builder;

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
      LoadFailed(:final message) => Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Semantics(
                liveRegion: true,
                child: Text(message, textAlign: TextAlign.center),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: controller.load,
                child: const Text('Retry'),
              ),
            ],
          ),
        ),
      ),
      Loaded(:final value) => builder(context, value),
    },
  );
}
