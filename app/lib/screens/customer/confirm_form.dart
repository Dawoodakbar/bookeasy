import 'package:material_ui/material_ui.dart';

import '../../api/api_error_code.dart';
import '../../api/api_exception.dart';
import '../../booking/customer_data.dart';
import '../../error_messages.dart';
import '../../widgets/app_page.dart';
import '../../widgets/dialogs.dart';
import '../../widgets/form_controller.dart';
import '../../widgets/form_widgets.dart';
import '../../widgets/page_widgets.dart';
import 'late_warning.dart';

/// The last page before booking or moving: details, a warning when it cannot
/// be changed afterwards, and one button that sends once.
class ConfirmForm extends StatefulWidget {
  const ConfirmForm({
    super.key,
    required this.customer,
    required this.title,
    required this.startsAt,
    required this.label,
    required this.busyLabel,
    required this.send,
    required this.describe,
    required this.onDone,
    required this.steps,
    required this.details,
    this.maybeSentMessage,
  });

  /// Null for the owner, who can always change it afterwards.
  final CustomerData? customer;
  final String title;
  final DateTime startsAt;
  final String label;
  final String busyLabel;

  /// Throws an [ApiException] when it fails.
  final Future<void> Function() send;
  final ErrorInfo Function(ApiException error) describe;
  final VoidCallback onDone;
  final Map<NextStep, VoidCallback> steps;
  final List<Widget> details;

  /// Asked before leaving when nobody knows whether sending worked.
  final String? maybeSentMessage;

  @override
  State<ConfirmForm> createState() => _ConfirmFormState();
}

class _ConfirmFormState extends State<ConfirmForm> {
  final _form = FormController();
  final _warningKey = GlobalKey();
  late bool _warns = _isLate;

  bool get _isLate =>
      widget.customer?.isTooLateToChange(widget.startsAt) ?? false;

  @override
  void dispose() {
    _form.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_isLate && !_warns) {
      // It became late while this page was open, so warn before sending.
      setState(() => _warns = true);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final warning = _warningKey.currentContext;
        if (warning != null) scrollToShow(warning);
      });
      return;
    }
    var taken = false;
    final done = await _form.submit(
      widget.send,
      describe: (error) {
        taken = error.code == ApiErrorCode.slotTaken;
        return widget.describe(error);
      },
    );
    if (!mounted) return;
    if (done) widget.onDone();
    // The page with the times explains it, and loads them again.
    if (taken) Navigator.pop(context, true);
  }

  bool get _asksToLeave => _form.maybeSaved && widget.maybeSentMessage != null;

  Future<void> _leave() async {
    if (_form.busy || !_asksToLeave) return;
    final leave = await confirmDiscard(
      context,
      maybeSaved: true,
      maybeMessage: widget.maybeSentMessage!,
      stayLabel: 'Stay here',
    );
    if (leave && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _form,
    builder: (context, _) => PopScope(
      // Leaving while sending would hide whether it worked.
      canPop: !_form.busy && !_asksToLeave,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: AppPage(
        title: widget.title,
        body: Form(
          key: _form.key,
          child: PageBody(
            children: [
              ...widget.details,
              const SizedBox(height: 16),
              if (_warns) ...[
                LateWarning(key: _warningKey),
                const SizedBox(height: 16),
              ],
              FormErrorBanner(form: _form, onRetry: _send, steps: widget.steps),
              if (!(_form.error?.isFinal ?? false))
                SubmitButton(
                  form: _form,
                  label: widget.label,
                  busyLabel: widget.busyLabel,
                  onPressed: _send,
                ),
            ],
          ),
        ),
      ),
    ),
  );
}
