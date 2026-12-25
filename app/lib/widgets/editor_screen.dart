import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../api/api_exception.dart';
import '../error_messages.dart';
import 'dialogs.dart';
import 'form_widgets.dart';

/// The frame around every owner form. It checks the fields, prevents double
/// saves, keeps what was typed when saving fails, and asks before unsaved
/// changes are lost.
class EditorScreen<T> extends StatefulWidget {
  const EditorScreen({
    super.key,
    required this.title,
    required this.dirty,
    required this.onChanged,
    required this.onSave,
    required this.builder,
    this.saveLabel = 'Save',
    this.busyLabel = 'Saving...',
    this.actions,
    this.closes = true,
  });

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

  @override
  State<EditorScreen<T>> createState() => _EditorScreenState<T>();
}

class _EditorScreenState<T> extends State<EditorScreen<T>> {
  final _form = GlobalKey<FormState>();
  bool _busy = false;
  String? _error;

  Future<void> _save() async {
    if (_busy) return;
    if (!_form.currentState!.validate()) {
      // On a long form, the field with the mistake may be off screen.
      setState(() => _error = checkFieldsMessage);
      return;
    }
    final focus = FocusManager.instance.primaryFocus;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final saved = await widget.onSave();
      if (mounted && widget.closes) Navigator.pop(context, saved);
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = saveErrorMessage(error);
      });
      // The fields could not hold focus while saving, so give it back.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && focus?.context != null) focus!.requestFocus();
      });
    }
  }

  Future<void> _leave() async {
    if (_busy || !await confirmDiscard(context)) return;
    if (!mounted) return;
    if (widget.closes) {
      Navigator.pop(context);
    } else {
      await SystemNavigator.pop();
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy && !widget.dirty,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _leave();
    },
    child: Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        actions: widget.actions?.call(_busy),
      ),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Form(
                key: _form,
                onChanged: widget.onChanged,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ExcludeFocus(
                      excluding: _busy,
                      child: IgnorePointer(
                        ignoring: _busy,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: widget.builder(context, _save),
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),
                    if (_error case final error?) ...[
                      ErrorBanner(error),
                      const SizedBox(height: 16),
                    ],
                    SubmitButton(
                      label: widget.saveLabel,
                      busyLabel: widget.busyLabel,
                      busy: _busy,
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
  );
}
