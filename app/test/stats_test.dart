import 'dart:async';

import 'package:bookeasy/app.dart';
import 'package:bookeasy/models/plain_date.dart';
import 'package:bookeasy/models/stats.dart';
import 'package:bookeasy/screens/owner/owner_shell.dart';
import 'package:bookeasy/screens/owner/stats_section.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_backend.dart';
import 'support/fake_business.dart';

/// A Monday.
const today = PlainDate(2027, 1, 4);
const owner = 'owner@example.com';

void main() {
  late FakeBackend backend;
  late FakeBusiness practice;

  setUp(() {
    backend = FakeBackend()..addUser(email: owner, role: 'owner');
    practice = backend.businessOf(owner)..setUpBookable();
    practice.now = DateTime.utc(2027, 1, 4, 5, 10); // 10:10 in Karachi.
  });

  void add(PlainDate date, String time, [String status = 'completed']) {
    final starts = DateTime.parse('${date}T$time:00+05:00');
    practice.appointments.add({
      'id': 'a${practice.appointments.length}',
      'guest': {'name': 'Omar', 'phone': null},
      'status': status,
      'startsAt': starts.toIso8601String(),
      'endsAt': starts.add(const Duration(minutes: 30)).toIso8601String(),
      'date': '$date',
      'startTime': time,
      'durationMin': 30,
      'priceCents': 250000,
      'currency': 'PKR',
      'service': {'id': 's', 'name': 'Cleaning'},
      'staff': {'id': 'x', 'name': 'Dr. Sara'},
    });
  }

  Future<void> start(
    WidgetTester tester, {
    Size size = const Size(390, 844),
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await tester.pumpWidget(
      BookEasyApp(
        auth: controllerFor(
          backend,
          FakeTokenStore(FakeBackend.tokenFor(owner)),
        ),
        client: backend.client,
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tapOn(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> tapText(WidgetTester tester, String text) =>
      tapOn(tester, find.text(text));
  Future<void> openStats(WidgetTester tester) =>
      tapOn(tester, find.byIcon(OwnerSection.stats.icon));

  /// The number on the card with this name.
  String numberOf(WidgetTester tester, String label) {
    final card = find.ancestor(
      of: find.text(label),
      matching: find.byType(Card),
    );
    final texts = tester.widgetList<Text>(
      find.descendant(of: card, matching: find.byType(Text)),
    );
    return texts.elementAt(1).data!;
  }

  List<String?> queries() => [
    for (final request in backend.requests)
      if (request.url.path.endsWith('/stats')) request.url.query,
  ];

  void addSome() {
    add(today.addDays(-7), '09:00');
    add(today.addDays(-14), '09:30');
    add(today.addDays(-6), '11:00');
    add(today.addDays(-5), '09:00', 'no_show');
    add(today.addDays(-3), '09:00', 'cancelled');
    add(today, '09:00', 'booked');
    add(today, '15:00', 'booked');
    add(today.addDays(-40), '09:00');
  }

  testWidgets('shows the last four weeks', (tester) async {
    addSome();
    await start(tester);
    await openStats(tester);
    expect(find.text('Tue 8 Dec 2026 to Mon 4 Jan 2027'), findsOneWidget);
    expect(numberOf(tester, 'Bookings'), '6');
    expect(numberOf(tester, 'Completed'), '3');
    expect(numberOf(tester, 'No-shows'), '1');
    expect(find.text('25% of marked visits'), findsOneWidget);
    expect(numberOf(tester, 'Not marked yet'), '1');
    expect(numberOf(tester, 'Still to come'), '1');
    expect(numberOf(tester, 'Cancelled'), '1');
    expect(
      find.text(
        'Most bookings start on Monday between 9:00 AM and 10:00 AM: 3.',
      ),
      findsOneWidget,
    );
    // Quiet hours in between are there, and so are quiet days.
    expect(find.bySemanticsLabel('9:00 AM: 4 bookings'), findsOneWidget);
    expect(find.bySemanticsLabel('10:00 AM: 0 bookings'), findsOneWidget);
    expect(find.bySemanticsLabel('3:00 PM: 1 booking'), findsOneWidget);
    expect(find.text('4:00 PM'), findsNothing);
    expect(find.bySemanticsLabel('Monday: 4 bookings'), findsOneWidget);
    expect(find.bySemanticsLabel('Sunday: 0 bookings'), findsOneWidget);
    expect(find.textContaining('whole weeks'), findsNothing);
  }, semanticsEnabled: true);

  testWidgets('a longer bar means more', (tester) async {
    addSome();
    await start(tester);
    await openStats(tester);
    final bars = tester
        .widgetList<FractionallySizedBox>(find.byType(FractionallySizedBox))
        .map((bar) => bar.widthFactor);
    expect(bars.take(7), [1, 0, 0.25, 0, 0, 0, 0.25]);
  });

  testWidgets('another period, also one of chosen dates', (tester) async {
    addSome();
    await start(tester);
    await openStats(tester);
    await tapText(tester, '7 days');
    expect(numberOf(tester, 'Bookings'), '4');
    await tapText(tester, '12 weeks');
    expect(numberOf(tester, 'Bookings'), '7');

    await tapText(tester, '7 days');
    Future<void> pick(String text) async {
      await tapOn(tester, find.byIcon(Icons.edit_outlined));
      await tester.enterText(find.byType(TextField), text);
      await tester.pumpAndSettle();
      await tapText(tester, 'OK');
    }

    await tapText(tester, 'Choose dates');
    await pick('12/29/2026');
    await pick('12/30/2026');
    expect(queries().last, 'from=2026-12-29&to=2026-12-30');
    expect(numberOf(tester, 'Bookings'), '2');
    expect(find.textContaining('whole weeks'), findsOneWidget);
    expect(find.text('No single hour of the week stands out.'), findsOneWidget);

    // A period that is too long cannot be chosen, and Cancel changes nothing.
    await tapText(tester, 'Choose dates');
    await pick('12/29/2025');
    await pick('12/30/2026');
    expect(find.text('Out of range.'), findsOneWidget);
    await tapText(tester, 'Cancel');
    expect(queries().last, 'from=2026-12-29&to=2026-12-30');
  });

  testWidgets('leads to the calendar to mark visits, and counts again', (
    tester,
  ) async {
    add(today.addDays(-9), '09:00', 'booked');
    await start(tester);
    // Whatever the calendar showed before does not hide the visit.
    await tapText(tester, 'Week');
    await openStats(tester);
    expect(find.text('1 visit is not marked yet'), findsOneWidget);
    expect(find.textContaining('% of'), findsNothing);
    await tapText(tester, 'Go to it');
    expect(find.text(today.addDays(-9).label), findsOneWidget);
    await tapOn(tester, find.textContaining('Omar'));
    await tapText(tester, 'No-show');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await openStats(tester);
    expect(find.text('100% of marked visits'), findsOneWidget);
    expect(find.textContaining('not marked yet'), findsNothing);
  });

  testWidgets('says when there is nothing, or only cancelled ones', (
    tester,
  ) async {
    await start(tester);
    await openStats(tester);
    expect(find.text('No bookings in this period'), findsOneWidget);
    add(today, '09:00', 'cancelled');
    await tapText(tester, '7 days');
    expect(numberOf(tester, 'Cancelled'), '1');
    expect(find.text('Busiest hours'), findsNothing);
  });

  testWidgets('never shows old numbers for a new period', (tester) async {
    addSome();
    await start(tester);
    await openStats(tester);
    final slow = backend.hold = Completer<void>();
    await tester.tap(find.text('7 days'));
    await tester.pump();
    expect(find.text('Bookings'), findsNothing);
    backend.hold = null;
    await tester.tap(find.text('12 weeks'));
    await tester.pumpAndSettle();
    slow.complete();
    await tester.pumpAndSettle();
    expect(numberOf(tester, 'Bookings'), '7');
  });

  testWidgets('can be tried again after an error', (tester) async {
    addSome();
    await start(tester);
    backend.offline = true;
    await openStats(tester);
    backend.offline = false;
    await tapText(tester, 'Try again');
    expect(numberOf(tester, 'Bookings'), '6');
  });

  for (final (size, scale) in const [
    (Size(320, 568), 1.0),
    (Size(320, 568), 2.0),
    (Size(1280, 500), 2.0),
  ]) {
    testWidgets('fits and is labelled at ${size.width.toInt()} wide, '
        'text x$scale', (tester) async {
      final semantics = tester.ensureSemantics();
      addSome();
      await start(tester, size: size, textScale: scale);
      await openStats(tester);
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      await tester.ensureVisible(find.text('Sunday'));
      await tester.pumpAndSettle();
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      semantics.dispose();
    });
  }

  test('percentages never hide a no-show', () {
    expect(percentLabel(0), '0%');
    expect(percentLabel(1 / 300), 'under 1%');
    expect(percentLabel(299 / 300), 'over 99%');
    expect(percentLabel(1), '100%');
    expect(percentLabel(1 / 8), '13%');
  });

  test('refuses hours that cannot exist', () {
    expect(() => Stats.fromJson({'hours': []}), throwsFormatException);
  });
}
