import 'package:material_ui/material_ui.dart';

import 'glass.dart';

/// A page with a title at the top. Where iOS has glass, the page runs on
/// behind the [bottomBar], so its [body] has to keep clear of that with the
/// padding of [MediaQuery]. PageBody does that.
///
/// It does not run on behind the title: a form that jumps to a field with a
/// mistake would hide it there.
class AppPage extends StatelessWidget {
  const AppPage({
    super.key,
    required this.title,
    required this.body,
    this.actions = const [],
    this.bottomBar,
  });

  final String title;
  final Widget body;
  final List<Widget> actions;
  final Widget? bottomBar;

  @override
  Widget build(BuildContext context) {
    final float = barsFloat(context);
    final canGoBack = ModalRoute.of(context)?.canPop ?? false;
    return Scaffold(
      extendBody: float,
      appBar: AppBar(
        title: Text(title),
        scrolledUnderElevation: hasGlass ? 0 : null,
        leadingWidth: hasGlass && canGoBack ? 68 : null,
        leading: hasGlass && canGoBack
            ? Center(
                child: GlassIconButton(
                  symbol: 'chevron.backward',
                  label: 'Back',
                  onPressed: () => Navigator.maybePop(context),
                ),
              )
            : null,
        actions: actions,
        actionsPadding: const EdgeInsets.only(right: 8),
      ),
      body: hasGlass ? _FadingTop(child: body) : body,
      bottomNavigationBar: bottomBar,
    );
  }
}

/// Lets the page fade out below the title instead of cutting it off.
class _FadingTop extends StatelessWidget {
  const _FadingTop({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).scaffoldBackgroundColor;
    return Stack(
      fit: StackFit.expand,
      children: [
        child,
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: 12,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [color, color.withValues(alpha: 0)],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
