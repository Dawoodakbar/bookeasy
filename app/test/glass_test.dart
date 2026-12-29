import 'package:bookeasy/app.dart';
import 'package:bookeasy/widgets/glass.dart';
import 'package:cupertino_native_better/cupertino_native_better.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_backend.dart';

/// Pages as on an iPhone with Liquid Glass. The glass itself is drawn by iOS,
/// so only the layout around it can be tested here.
void main() {
  late FakeBackend backend;

  setUp(() {
    backend = FakeBackend()..addUser(role: 'owner');
    debugHasGlass = true;
    PlatformVersion.debugForceFallbacks = true;
  });

  tearDown(() {
    debugHasGlass = null;
    PlatformVersion.reset();
  });

  Future<void> start(
    WidgetTester tester, {
    bool screenReader = false,
    double textScale = 1,
    Size size = const Size(390, 844),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(top: 59, bottom: 34);
    tester.platformDispatcher
      ..textScaleFactorTestValue = textScale
      ..accessibilityFeaturesTestValue = FakeAccessibilityFeatures(
        accessibleNavigation: screenReader,
      );
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    final store = FakeTokenStore(FakeBackend.tokenFor('sara@example.com'));
    // What the add-on shows instead of iOS's own buttons does not have to fit.
    final report = FlutterError.onError;
    FlutterError.onError = (details) {
      if ('$details'.contains('cupertino_native_better')) return;
      report?.call(details);
    };
    await tester.pumpWidget(
      BookEasyApp(auth: controllerFor(backend, store), client: backend.client),
    );
    await tester.pumpAndSettle();
    // The add-on waits a moment before it makes its first native view.
    await tester.pump(const Duration(seconds: 1));
    FlutterError.onError = report;
  }

  void bookable() => backend.businessOf('sara@example.com').setUpBookable();

  double barBottom(WidgetTester tester) =>
      tester.getBottomLeft(find.byType(AppBar).last).dy;

  testWidgets('a form starts below the bar', (tester) async {
    await start(tester);

    final top = tester
        .getTopLeft(find.textContaining('Tell us about your practice'))
        .dy;
    expect(top, greaterThanOrEqualTo(barBottom(tester)));
  });

  testWidgets('a form shows a mistake at the top below the bar', (
    tester,
  ) async {
    await start(tester, size: const Size(390, 500));
    await tester.ensureVisible(find.byType(MainButton));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(MainButton));
    await tester.pumpAndSettle();

    final name = find.widgetWithText(TextFormField, 'Practice name');
    expect(tester.getTopLeft(name).dy, greaterThanOrEqualTo(barBottom(tester)));
  });

  testWidgets('a page starts below the bar and runs on behind the menu', (
    tester,
  ) async {
    bookable();
    await start(tester);

    expect(
      tester.getTopLeft(find.text('Calendar').first).dy,
      greaterThanOrEqualTo(barBottom(tester)),
    );
    expect(
      tester.getBottomLeft(find.byType(SingleChildScrollView).last).dy,
      844,
    );
  });

  testWidgets('with a screen reader the page stops at the menu', (
    tester,
  ) async {
    bookable();
    await start(tester, screenReader: true);

    expect(
      tester.getBottomLeft(find.byType(SingleChildScrollView).last).dy,
      lessThanOrEqualTo(tester.getTopLeft(find.byType(GlassTabBar)).dy),
    );
    expect(find.byType(CNTabBar), findsOneWidget);
    expect(find.byType(CNButton), findsNWidgets(2), reason: 'only in the bar');
    expect(find.byType(CNSegmentedControl), findsNothing);
  });

  testWidgets('a glass dialog asks before losing changes', (tester) async {
    await start(tester);
    final name = find.widgetWithText(TextFormField, 'Practice name');
    await tester.enterText(name, 'Bright Dental');
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(find.byType(GlassPanel), findsOneWidget);
    expect(find.text('Discard your changes?'), findsOneWidget);
    await tester.tap(find.text('Keep editing'));
    await tester.pumpAndSettle();
    expect(find.byType(GlassPanel), findsNothing);
    expect(find.text('Bright Dental'), findsOneWidget);
  });

  for (final (size, scale) in const [
    (Size(320, 640), 1.0),
    (Size(320, 640), 2.0),
    (Size(390, 844), 3.0),
  ]) {
    testWidgets('fits at ${size.width.toInt()} wide, text x$scale', (
      tester,
    ) async {
      bookable();
      await start(tester, size: size, textScale: scale);

      expect(tester.takeException(), isNull);
      expect(
        find.byType(CNSegmentedControl),
        scale > 1.3 ? findsNothing : findsOneWidget,
      );
    });
  }
}
