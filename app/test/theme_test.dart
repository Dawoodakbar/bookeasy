import 'package:bookeasy/theme.dart';
import 'package:bookeasy/widgets/app_dialog.dart';
import 'package:bookeasy/widgets/glass.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// The look on phones without Liquid Glass, such as Android.
void main() {
  setUp(() => debugHasGlass = false);
  tearDown(() => debugHasGlass = null);

  Future<ColorScheme> show(WidgetTester tester, Widget child) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(body: Center(child: child)),
      ),
    );
    return Theme.of(tester.element(find.byType(Scaffold))).colorScheme;
  }

  TextStyle styleOf(WidgetTester tester, String text) => tester
      .widget<RichText>(
        find.descendant(of: find.text(text), matching: find.byType(RichText)),
      )
      .text
      .style!;

  testWidgets('the chosen view stands out in a switch', (tester) async {
    final colors = await show(
      tester,
      ViewSwitch(labels: const ['Day', 'Week'], selected: 1, onSelect: (_) {}),
    );
    Color? behind(String label) => tester
        .widget<Material>(
          find
              .ancestor(of: find.text(label), matching: find.byType(Material))
              .first,
        )
        .color;

    expect(behind('Week'), colors.primary);
    expect(styleOf(tester, 'Week').color, colors.onPrimary);
    expect(behind('Day'), isNot(colors.primary));
    expect(styleOf(tester, 'Day').color, colors.onSurface);
  });

  testWidgets('a menu has room beside its text', (tester) async {
    await show(
      tester,
      const DropdownMenu<int>(
        label: Text('Staff'),
        initialSelection: 0,
        dropdownMenuEntries: [DropdownMenuEntry(value: 0, label: 'Everyone')],
      ),
    );

    final gap =
        tester.getTopLeft(find.text('Staff').first).dx -
        tester.getTopLeft(find.byType(TextField)).dx;
    expect(gap, greaterThanOrEqualTo(12));
  });

  testWidgets('a dialog has a title larger than its text', (tester) async {
    await show(
      tester,
      const AppDialog(
        title: 'Cancel this appointment?',
        content: Text('Someone else can then book this time.'),
        buttons: [],
      ),
    );

    expect(
      styleOf(tester, 'Cancel this appointment?').fontSize,
      greaterThan(
        styleOf(tester, 'Someone else can then book this time.').fontSize!,
      ),
    );
  });
}
