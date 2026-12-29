import 'package:material_ui/material_ui.dart';

import '../../booking/customer_data.dart';
import '../../browse/practice_code.dart';
import '../../error_messages.dart';
import '../../models/practice.dart';
import '../../widgets/app_page.dart';
import '../../widgets/form_controller.dart';
import '../../widgets/form_widgets.dart';
import '../../widgets/page_widgets.dart';
import 'practice_screen.dart';

class CodeScreen extends StatefulWidget {
  const CodeScreen({super.key, required this.customer, required this.onGone});

  final CustomerData customer;

  /// Passed on to the practice page.
  final VoidCallback onGone;

  @override
  State<CodeScreen> createState() => _CodeScreenState();
}

class _CodeScreenState extends State<CodeScreen> {
  final _form = FormController();
  final _code = TextEditingController();

  @override
  void dispose() {
    _form.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _find() async {
    late final Practice practice;
    final done = await _form.submit(
      () async => practice = await widget.customer.practicesApi.practiceByCode(
        cleanCode(_code.text),
      ),
      describe: codeError,
    );
    if (!done || !mounted) return;
    await Navigator.pushReplacement(
      context,
      MaterialPageRoute<void>(
        builder: (_) => PracticeScreen(
          api: widget.customer.practicesApi,
          customer: widget.customer,
          id: practice.id,
          loaded: practice,
          onGone: widget.onGone,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) =>
      ListenableBuilder(listenable: _form, builder: (_, _) => _page());

  Widget _page() => AppPage(
    title: 'Enter a code',
    body: PageBody(
      children: [
        const Text(
          'Your dentist can give you a code with $codeLength letters and '
          'numbers. Capitals, spaces and dashes do not matter.',
        ),
        const SizedBox(height: 16),
        Form(
          key: _form.key,
          child: TextFormField(
            key: _form['code'].key,
            controller: _code,
            focusNode: _form['code'].focus,
            onChanged: _form['code'].changed,
            autofocus: true,
            readOnly: _form.busy,
            autocorrect: false,
            enableSuggestions: false,
            textCapitalization: TextCapitalization.characters,
            textInputAction: TextInputAction.go,
            onFieldSubmitted: (_) => _find(),
            validator: _form['code'].check(validateCode),
            decoration: const InputDecoration(
              labelText: 'Practice code',
              errorMaxLines: 6,
            ),
          ),
        ),
        const SizedBox(height: 16),
        FormErrorBanner(form: _form, onRetry: _find),
        SubmitButton(
          form: _form,
          label: 'Find practice',
          busyLabel: 'Looking...',
          onPressed: _find,
        ),
      ],
    ),
  );
}
