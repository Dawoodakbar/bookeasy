import 'package:material_ui/material_ui.dart';

import '../auth/auth_controller.dart';
import '../error_messages.dart';
import 'glass.dart';

class LogOutButton extends StatelessWidget {
  const LogOutButton({
    super.key,
    required this.auth,
    this.label = 'Log out',
    this.confirm,
    this.inAppBar = false,
    this.enabled = true,
  });

  final AuthController auth;
  final String label;

  /// Asked first, when there is something to lose.
  final Future<bool> Function()? confirm;

  /// Shrinks to an icon when large text would push out the page title.
  final bool inAppBar;
  final bool enabled;

  Future<void> _logOut(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    if (confirm case final confirm? when !await confirm()) return;
    if (!await auth.logOut() && messenger.mounted) {
      messenger.showSnackBar(
        const SnackBar(content: Text(logOutFailedMessage)),
      );
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: auth,
    builder: (context, _) {
      final onPressed = enabled && !auth.loggingOut
          ? () => _logOut(context)
          : null;
      if (inAppBar && hasGlass) {
        return GlassIconButton(
          symbol: 'rectangle.portrait.and.arrow.right',
          label: label,
          onPressed: onPressed,
        );
      }
      const icon = Icon(Icons.logout);
      final textScale = MediaQuery.textScalerOf(context).scale(1);
      if (inAppBar && MediaQuery.sizeOf(context).width < 300 * textScale) {
        return IconButton(onPressed: onPressed, tooltip: label, icon: icon);
      }
      return TextButton.icon(
        onPressed: onPressed,
        icon: icon,
        label: Text(label),
      );
    },
  );
}
