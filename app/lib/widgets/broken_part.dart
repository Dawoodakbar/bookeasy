import 'package:flutter/widgets.dart';

import '../error_messages.dart';

/// Replaces a part of a page that could not be built. It may not have a theme
/// or any other widget around it, so it brings everything it needs.
class BrokenPart extends StatelessWidget {
  // The error itself is logged elsewhere, and never shown.
  const BrokenPart(FlutterErrorDetails _, {super.key});

  @override
  Widget build(BuildContext context) => const Directionality(
    textDirection: TextDirection.ltr,
    child: ColoredBox(
      color: Color(0xFFFFFFFF),
      child: Center(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Text(
            brokenPartMessage,
            textAlign: TextAlign.center,
            overflow: TextOverflow.fade,
            style: TextStyle(
              color: Color(0xFF1F1F1F),
              fontSize: 16,
              decoration: TextDecoration.none,
            ),
          ),
        ),
      ),
    ),
  );
}
