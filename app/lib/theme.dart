import 'package:material_ui/material_ui.dart';

/// The look of the whole app, on every platform. The glass that iOS draws on
/// top of it is in widgets/glass.dart.
ThemeData buildTheme() {
  final colors = ColorScheme.fromSeed(seedColor: const Color(0xFF00696E));
  final soft = colors.secondaryContainer.withValues(alpha: 0.7);
  const buttonShape = StadiumBorder();
  final field = FieldBorder(
    borderRadius: BorderRadius.circular(16),
    borderSide: BorderSide(color: colors.outlineVariant),
  );
  final fields = InputDecorationThemeData(
    filled: true,
    fillColor: colors.surfaceContainerLowest,
    border: field,
    enabledBorder: field,
    disabledBorder: field,
    focusedBorder: field.copyWith(
      borderSide: BorderSide(color: colors.primary, width: 2),
    ),
    errorBorder: field.copyWith(borderSide: BorderSide(color: colors.error)),
    focusedErrorBorder: field.copyWith(
      borderSide: BorderSide(color: colors.error, width: 2),
    ),
  );
  final theme = ThemeData(
    colorScheme: colors,
    scaffoldBackgroundColor: colors.surfaceContainerLow,
  );
  final text = _text(theme.textTheme);

  return theme.copyWith(
    textTheme: text,
    appBarTheme: AppBarThemeData(
      backgroundColor: colors.surfaceContainerLow,
      titleTextStyle: text.titleLarge?.copyWith(
        fontSize: 18,
        color: colors.onSurface,
      ),
    ),
    cardTheme: CardThemeData(
      color: colors.surfaceContainerLowest,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
    ),
    dialogTheme: DialogThemeData(
      barrierColor: Colors.black.withValues(alpha: 0.3),
      backgroundColor: colors.surfaceContainerLowest,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(32)),
      // Without a size here, the title would be as small as the text below it.
      titleTextStyle: text.titleLarge?.copyWith(
        fontSize: 22,
        color: colors.onSurface,
      ),
    ),
    inputDecorationTheme: fields,
    dropdownMenuTheme: DropdownMenuThemeData(inputDecorationTheme: fields),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(64, 52),
        shape: buttonShape,
        textStyle: text.titleMedium,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(64, 44),
        backgroundColor: soft,
        foregroundColor: colors.onSecondaryContainer,
        side: BorderSide.none,
        shape: buttonShape,
        textStyle: text.titleSmall,
      ),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: SegmentedButton.styleFrom(
        minimumSize: const Size(64, 44),
        backgroundColor: colors.surfaceContainerLowest,
        foregroundColor: colors.onSurface,
        selectedBackgroundColor: colors.primary,
        selectedForegroundColor: colors.onPrimary,
        side: BorderSide(color: colors.secondaryContainer),
        textStyle: text.titleSmall,
      ),
    ),
    listTileTheme: ListTileThemeData(
      minVerticalPadding: 14,
      titleTextStyle: text.titleMedium?.copyWith(color: colors.onSurface),
      subtitleTextStyle: text.bodyMedium?.copyWith(
        color: colors.onSurfaceVariant,
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: colors.surfaceContainerLowest,
      selectedColor: colors.primary,
      labelStyle: text.titleSmall?.copyWith(
        color: WidgetStateColor.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? colors.onPrimary
              : colors.onSurface,
        ),
      ),
      showCheckmark: false,
      side: BorderSide.none,
      shape: buttonShape,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
    ),
    checkboxTheme: CheckboxThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    dividerTheme: DividerThemeData(color: colors.outlineVariant),
  );
}

/// Tighter letters and stronger headings, like Apple's own apps.
TextTheme _text(TextTheme base) {
  TextStyle? heading(TextStyle? style, double spacing) =>
      style?.copyWith(letterSpacing: spacing, fontWeight: FontWeight.w700);
  TextStyle? label(TextStyle? style) =>
      style?.copyWith(letterSpacing: 0, fontWeight: FontWeight.w600);
  TextStyle? body(TextStyle? style, [double spacing = 0]) =>
      style?.copyWith(letterSpacing: spacing);
  return base.copyWith(
    displaySmall: heading(base.displaySmall, -0.5),
    headlineMedium: heading(base.headlineMedium, -0.5),
    headlineSmall: heading(base.headlineSmall, -0.4),
    titleLarge: heading(base.titleLarge, -0.3),
    titleMedium: label(base.titleMedium),
    titleSmall: label(base.titleSmall),
    labelLarge: label(base.labelLarge),
    labelMedium: body(base.labelMedium),
    labelSmall: body(base.labelSmall),
    bodyLarge: body(base.bodyLarge, -0.3),
    bodyMedium: body(base.bodyMedium, -0.15),
    bodySmall: body(base.bodySmall),
  );
}

/// A line all around, but with the label inside the field instead of on the
/// line.
class FieldBorder extends OutlineInputBorder {
  const FieldBorder({super.borderSide, super.borderRadius});

  @override
  bool get isOutline => false;

  @override
  FieldBorder copyWith({
    BorderSide? borderSide,
    BorderRadius? borderRadius,
    double? gapPadding,
  }) => FieldBorder(
    borderSide: borderSide ?? this.borderSide,
    borderRadius: borderRadius ?? this.borderRadius,
  );

  @override
  FieldBorder scale(double t) => FieldBorder(
    borderSide: borderSide.scale(t),
    borderRadius: borderRadius * t,
  );

  @override
  ShapeBorder? lerpFrom(ShapeBorder? a, double t) =>
      a is FieldBorder ? _between(a, this, t) : super.lerpFrom(a, t);

  @override
  ShapeBorder? lerpTo(ShapeBorder? b, double t) =>
      b is FieldBorder ? _between(this, b, t) : super.lerpTo(b, t);

  static FieldBorder _between(FieldBorder a, FieldBorder b, double t) =>
      FieldBorder(
        borderSide: BorderSide.lerp(a.borderSide, b.borderSide, t),
        borderRadius: BorderRadius.lerp(a.borderRadius, b.borderRadius, t)!,
      );

  @override
  void paint(
    Canvas canvas,
    Rect rect, {
    double? gapStart,
    double gapExtent = 0,
    double gapPercentage = 0,
    TextDirection? textDirection,
  }) => super.paint(canvas, rect, textDirection: textDirection);
}
