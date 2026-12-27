import 'package:material_ui/material_ui.dart';

import '../../widgets/page_widgets.dart';

/// Shown before booking or moving to a time that is less than 24 hours away.
class LateWarning extends StatelessWidget {
  const LateWarning({super.key});

  @override
  Widget build(BuildContext context) => const HintCard(
    announce: true,
    icon: Icons.warning_amber,
    title: 'You will not be able to change this',
    message:
        'It starts in less than 24 hours. Once you confirm, you cannot '
        'change or cancel it in the app.',
  );
}
