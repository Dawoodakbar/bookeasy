import 'package:cupertino_native_better/cupertino_native_better.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// Lets tests lay out pages as with glass.
@visibleForTesting
bool? debugHasGlass;

/// Whether iOS can draw its own Liquid Glass, which it can from iOS 26.
bool get hasGlass =>
    debugHasGlass ??
    (!kIsWeb &&
        defaultTargetPlatform == TargetPlatform.iOS &&
        PlatformVersion.isIOS26OrLater);

/// Whether bars may float over the page. VoiceOver cannot find a glass bar by
/// touch when there is a list behind it, so then the page stops at the bar.
bool barsFloat(BuildContext context) =>
    hasGlass && !MediaQuery.accessibleNavigationOf(context);

/// Whether buttons and pickers inside a page can be the ones from iOS.
/// VoiceOver would not find them by touch, and large text needs more room than
/// they give.
bool controlsAreNative(BuildContext context) =>
    barsFloat(context) && MediaQuery.textScalerOf(context).scale(10) <= 13;

/// Keeps the glass, which iOS draws, below dialogs and new pages.
List<NavigatorObserver> glassObservers() => [
  if (hasGlass) CNTabBarRouteObserver(),
];

typedef GlassTab = ({String label, String symbol, String selectedSymbol});

/// The system's floating tab bar. Only use it where [hasGlass].
class GlassTabBar extends StatelessWidget {
  const GlassTabBar({
    super.key,
    required this.tabs,
    required this.selected,
    required this.onSelect,
  });

  final List<GlassTab> tabs;
  final int selected;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) => CNTabBar(
    items: [
      for (final (:label, :symbol, :selectedSymbol) in tabs)
        CNTabBarItem(
          label: label,
          icon: CNSymbol(symbol, size: 18),
          activeIcon: CNSymbol(selectedSymbol, size: 18),
        ),
    ],
    currentIndex: selected,
    onTap: onSelect,
    tint: Theme.of(context).colorScheme.primary,
  );
}

/// A round button for the bar at the top. Only use it where [hasGlass].
class GlassIconButton extends StatelessWidget {
  const GlassIconButton({
    super.key,
    required this.symbol,
    required this.label,
    required this.onPressed,
  });

  /// The name of one of Apple's icons (SF Symbols).
  final String symbol;

  /// For screen readers.
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 4),
    child: CNButton.icon(
      icon: CNSymbol(symbol, size: 16),
      semanticLabel: label,
      enabled: onPressed != null,
      onPressed: onPressed,
    ),
  );
}

/// The button that a page is for.
class MainButton extends StatelessWidget {
  const MainButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.isDangerous = false,
    this.isWide = true,
  }) : isAdd = false;

  /// Small, with a plus. Goes beside a heading.
  const MainButton.add({
    super.key,
    required this.label,
    required this.onPressed,
  }) : isAdd = true,
       isDangerous = false,
       isWide = false;

  final String label;
  final VoidCallback? onPressed;
  final bool isDangerous;
  final bool isAdd;

  /// Whether it fills the width that it gets.
  final bool isWide;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    if (controlsAreNative(context)) {
      return CNButton(
        label: label,
        icon: isAdd ? const CNSymbol('plus', size: 15) : null,
        enabled: onPressed != null,
        onPressed: onPressed,
        tint: isDangerous ? colors.error : colors.primary,
        config: CNButtonConfig(
          style: CNButtonStyle.prominentGlass,
          minHeight: isAdd ? 44 : 52,
          shrinkWrap: !isWide,
          imagePadding: 6,
          labelFontWeight: FontWeight.w600,
        ),
      );
    }
    if (isAdd) {
      return FilledButton.icon(
        style: FilledButton.styleFrom(minimumSize: const Size(64, 48)),
        onPressed: onPressed,
        icon: const Icon(Icons.add),
        label: Text(label),
      );
    }
    return FilledButton(
      style: isDangerous
          ? FilledButton.styleFrom(
              backgroundColor: colors.error,
              foregroundColor: colors.onError,
            )
          : null,
      onPressed: onPressed,
      child: Text(label),
    );
  }
}

/// A switch between a few views of the same thing.
class ViewSwitch extends StatelessWidget {
  const ViewSwitch({
    super.key,
    required this.labels,
    required this.selected,
    required this.onSelect,
  });

  final List<String> labels;
  final int selected;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) => controlsAreNative(context)
      ? SizedBox(
          width: 80.0 * labels.length,
          child: CNSegmentedControl(
            labels: labels,
            selectedIndex: selected,
            onValueChanged: onSelect,
            height: 36,
          ),
        )
      : SegmentedButton<int>(
          showSelectedIcon: false,
          segments: [
            for (final (i, label) in labels.indexed)
              ButtonSegment(value: i, label: Text(label)),
          ],
          selected: {selected},
          onSelectionChanged: (choice) => onSelect(choice.single),
        );
}

/// A sheet of glass behind [child]. Only use it where [hasGlass].
class GlassPanel extends StatelessWidget {
  const GlassPanel({super.key, required this.child, this.radius = 34});

  final Widget child;
  final double radius;

  @override
  Widget build(BuildContext context) => LiquidGlassContainer(
    config: LiquidGlassConfig(
      shape: CNGlassEffectShape.rect,
      cornerRadius: radius,
    ),
    child: child,
  );
}
