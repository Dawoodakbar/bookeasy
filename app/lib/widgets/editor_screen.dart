import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../api/api_exception.dart';
import '../error_messages.dart';
import 'app_page.dart';
import 'dialogs.dart';
import 'form_controller.dart';
import 'form_widgets.dart';
import 'page_widgets.dart';

/// The frame around every owner form. It checks the fields, prevents double
/// saves, keeps what was typed when saving fails, and asks before unsaved
/// changes are lost.
class EditorScreen<T> extends StatefulWidget {
  const EditorScreen({
    super.key,
    required this.form,
    required this.title,
    required this.dirty,
    required this.onChanged,
    required this.onSave,
    required this.builder,
    this.saveLabel = 'Save',
    this.busyLabel = 'Saving...',
    this.actions,
    this.closes = true,
    this.limitMessage,
  });

  /// The parent disposes it.
  final FormController form;
  final String title;

  /// Whether there are unsaved changes.
  final bool dirty;

  /// Called after a field changes, so the parent can work out [dirty] again.
  final VoidCallback onChanged;

  /// Throws an [ApiException] when saving fails.
  final Future<T> Function() onSave;

  /// Builds the fields. Call `save` from the last field's Enter key.
  final List<Widget> Function(BuildContext context, VoidCallback save) builder;

  final String saveLabel;
  final String busyLabel;
  final List<Widget>? Function(bool busy)? actions;

  /// Whether to close this screen, with the saved value, after saving. When
  /// false there is nothing behind it, so Back leaves the app.
  final bool closes;

  /// Shown when the practice has the most of these it can have.
  final String? limitMessage;

  @override
  State<EditorScreen<T>> createState() => _EditorScreenState<T>();
}

class _EditorScreenState<T> extends State<EditorScreen<T>> {
  FormController get _form => widget.form;

  Future<void> _save() async {
    late final T saved;
    final done = await _form.submit(
      () async => saved = await widget.onSave(),
      describe: (error) => saveError(error, limitMessage: widget.limitMessage),
    );
    if (done && mounted && widget.closes) Navigator.pop(context, saved);
  }

  Future<void> _leave() async {
    if (_form.busy) return;
    final leave = await confirmDiscard(context, maybeSaved: _form.maybeSaved);
    if (!leave || !mounted) return;
    if (widget.closes) {
      Navigator.pop(context);
    } else {
      await SystemNavigator.pop();
    }
  }

  @override
  Widget build(BuildContext context) =>
      ListenableBuilder(listenable: _form, builder: (_, _) => _page(context));

  Widget _page(BuildContext context) => PopScope(
    canPop: !_form.busy && !widget.dirty,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _leave();
    },
    child: AppPage(
      title: widget.title,
      actions: widget.actions?.call(_form.busy) ?? const [],
      body: Builder(
        builder: (context) => SafeArea(
          top: false,
          bottom: false,
          child: Align(
            alignment: Alignment.topCenter,
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16) + clearOfBars(context),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: Form(
                  key: _form.key,
                  onChanged: widget.onChanged,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ExcludeFocus(
                        excluding: _form.busy,
                        child: IgnorePointer(
                          ignoring: _form.busy,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: widget.builder(context, _save),
                          ),
                        ),
                      ),
                      const SizedBox(height: 24),
                      FormErrorBanner(form: _form, onRetry: _save),
                      SubmitButton(
                        form: _form,
                        label: widget.saveLabel,
                        busyLabel: widget.busyLabel,
                        onPressed: _save,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
