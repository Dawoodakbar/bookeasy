import 'package:bookeasy/app.dart';
import 'package:bookeasy/browse/browse_controllers.dart';
import 'package:bookeasy/models/plain_date.dart';
import 'package:bookeasy/screens/customer/times_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_backend.dart';
import 'support/fake_business.dart';

const today = PlainDate(2027, 1, 4);

void main() {
  late FakeBackend backend;
  late FakeBusiness practice;
  late ({String service, String sara, String ali}) ids;

  setUp(() {
    backend = FakeBackend()..addUser();
    practice = backend.businessOf('owner@example.com');
    ids = practice.setUpBookable();
  });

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
    final store = FakeTokenStore(FakeBackend.tokenFor('sara@example.com'));
    await tester.pumpWidget(
      BookEasyApp(
        auth: controllerFor(backend, store),
        client: backend.client,
        now: () => practice.now,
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

  Future<void> type(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(TextField), text);
    await tester.pump(PracticeSearchController.typingDelay);
    await tester.pumpAndSettle();
  }

  Finder day(PlainDate date, String status) =>
      find.bySemanticsLabel('${date.label}, $status');

  Future<void> openTimes(WidgetTester tester, String who) async {
    await tapText(tester, 'Bright Dental');
    await tapText(tester, 'Cleaning');
    await tapText(tester, who);
  }

  testWidgets('from search to the confirm page, without a booking', (
    tester,
  ) async {
    practice
      ..addSlots(today, ['09:00', '12:00', '17:15'], staffIds: [ids.sara])
      ..addSlots(today, ['17:30'], staffIds: [ids.ali, ids.sara]);
    backend.businessOf('other@example.com').setUpBookable(name: 'Other Teeth');
    await start(tester);
    expect(find.text('2 practices'), findsOneWidget);
    await type(tester, 'bright');
    expect(find.text('1 practice'), findsOneWidget);
    expect(find.text('Other Teeth'), findsNothing);

    await tapText(tester, 'Bright Dental');
    expect(find.text('1 Main Road'), findsOneWidget);
    expect(find.text('30 min - PKR 2,500'), findsOneWidget);
    await tapText(tester, 'Cleaning');
    final names = [
      for (final tile in tester.widgetList<ListTile>(find.byType(ListTile)))
        (tile.title! as Text).data,
    ];
    expect(names, ['Anyone available', 'Dr. Ali', 'Dr. Sara']);

    await tapText(tester, 'Anyone available');
    expect(find.text('Today, Mon 4 Jan 2027'), findsOneWidget);
    expect(find.textContaining('shown in Karachi time'), findsOneWidget);
    for (final part in ['Morning', 'Afternoon', 'Evening']) {
      expect(find.text(part), findsOneWidget);
    }
    expect(day(today, 'has free times'), findsOneWidget);
    expect(day(today.addDays(1), 'no free times'), findsOneWidget);

    await tapText(tester, '5:30 PM');
    for (final text in [
      'Bright Dental\n1 Main Road',
      'Cleaning',
      'Anyone available (free then: Dr. Ali, Dr. Sara)',
      'Mon 4 Jan 2027',
      '5:30 PM, Karachi time',
      'PKR 2,500',
    ]) {
      expect(find.text(text), findsOneWidget);
    }
    expect(find.text('Book appointment'), findsOneWidget);
    expect(backend.log, everyElement(startsWith('GET')));
  });

  testWidgets('a staff member only shows their own times', (tester) async {
    practice
      ..addSlots(today, ['09:00'], staffIds: [ids.sara])
      ..addSlots(today, ['10:00'], staffIds: [ids.ali]);
    await start(tester);
    await openTimes(tester, 'Dr. Ali');
    expect(find.text('10:00 AM'), findsOneWidget);
    expect(find.text('9:00 AM'), findsNothing);
    expect(
      backend.requests.last.url.queryParameters,
      containsPair('staffId', ids.ali),
    );
  });

  testWidgets('times and dates are the practice\'s, not the device\'s', (
    tester,
  ) async {
    // It is still Sunday in most of the world.
    ids =
        (practice
              ..services.clear()
              ..staff.clear())
            .setUpBookable(timezone: 'Pacific/Auckland');
    practice.addSlots(
      today,
      ['00:15', '23:45'],
      staffIds: [ids.sara],
      offset: '+13:00',
    );
    await start(tester);
    await openTimes(tester, 'Dr. Sara');
    expect(find.textContaining('shown in Auckland time'), findsOneWidget);
    expect(find.text('Today, Mon 4 Jan 2027'), findsOneWidget);
    expect(find.text('12:15 AM'), findsOneWidget);
    await tapText(tester, '11:45 PM');
    expect(find.text('Mon 4 Jan 2027'), findsOneWidget);
    expect(find.text('11:45 PM, Auckland time'), findsOneWidget);
  });

  testWidgets('a time that comes twice can be told apart', (tester) async {
    practice
      ..addSlots(today, ['01:30'], staffIds: [ids.sara], offset: '-04:00')
      ..addSlots(today, ['01:30'], staffIds: [ids.sara], offset: '-05:00');
    await start(tester);
    await openTimes(tester, 'Dr. Sara');
    expect(find.textContaining('The clocks go back'), findsOneWidget);
    expect(find.text('1:30 AM (first)'), findsOneWidget);
    await tapText(tester, '1:30 AM (second)');
    expect(find.text('1:30 AM (second), Karachi time'), findsOneWidget);
  });

  testWidgets('offers the next free day, far away too', (tester) async {
    practice.addSlots(today.addDays(50), ['09:00'], staffIds: [ids.sara]);
    await start(tester);
    await openTimes(tester, 'Dr. Sara');
    expect(find.text('No free times on this day.'), findsOneWidget);
    await tapText(tester, 'Next free day: Tue 23 Feb 2027');
    expect(find.text('9:00 AM'), findsOneWidget);
    await tapOn(tester, find.byTooltip('Earlier days'));
    expect(find.text('9:00 AM'), findsNothing);
  });

  testWidgets('says when there is nothing until the last day', (tester) async {
    await start(tester);
    await openTimes(tester, 'Dr. Sara');
    expect(find.textContaining('up to Sun 4 Apr 2027'), findsOneWidget);
    expect(find.textContaining('Try "Anyone available"'), findsOneWidget);
  });

  testWidgets('times refresh on return, on pull down and by button', (
    tester,
  ) async {
    void only(String time) => practice
      ..slots.clear()
      ..addSlots(today, [time], staffIds: [ids.sara]);
    only('09:00');
    await start(tester);
    await openTimes(tester, 'Dr. Sara');

    only('10:00');
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pumpAndSettle();
    expect(find.text('9:00 AM'), findsNothing);
    expect(find.text('10:00 AM'), findsOneWidget);

    only('11:00');
    await tester.fling(find.text('Morning'), const Offset(0, 400), 1000);
    await tester.pumpAndSettle();
    expect(find.text('11:00 AM'), findsOneWidget);

    backend.offline = true;
    await tapOn(tester, find.byTooltip('Refresh times'));
    expect(find.textContaining('What you see may be old'), findsOneWidget);
    expect(find.text('11:00 AM'), findsOneWidget);
  });

  void onlyTime(String time) => practice
    ..slots.clear()
    ..addSlots(practice.today, [time], staffIds: [ids.sara]);

  Future<void> back(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
  }

  Future<void> minute(WidgetTester tester) async {
    await tester.pump(TimesScreen.updateInterval);
    await tester.pumpAndSettle();
  }

  testWidgets('times update by themselves, but only while they are seen', (
    tester,
  ) async {
    onlyTime('09:00');
    await start(tester);
    await openTimes(tester, 'Dr. Sara');
    onlyTime('10:00');
    await minute(tester);
    expect(find.text('9:00 AM'), findsNothing);

    // Behind the summary nothing is asked, and coming back updates at once.
    await tapText(tester, '10:00 AM');
    var requests = backend.requests.length;
    await minute(tester);
    expect(backend.requests, hasLength(requests));
    onlyTime('11:00');
    await back(tester);
    expect(find.text('11:00 AM'), findsOneWidget);

    // In the background nothing is asked either.
    requests = backend.requests.length;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await minute(tester);
    expect(backend.requests, hasLength(requests));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();

    // Midnight at the practice.
    practice.today = today.addDays(1);
    onlyTime('12:00');
    await minute(tester);
    expect(find.text('Today, Tue 5 Jan 2027'), findsOneWidget);
    expect(find.text('12:00 PM'), findsOneWidget);

    await back(tester);
    requests = backend.requests.length;
    await minute(tester);
    expect(backend.requests, hasLength(requests));
  });

  testWidgets('an update keeps the day, the scroll position and the peace', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final times = [
      for (var hour = 9; hour < 18; hour++)
        for (final quarter in ['00', '15', '30', '45'])
          '${'$hour'.padLeft(2, '0')}:$quarter',
    ];
    practice
      ..addSlots(today, times, staffIds: [ids.sara])
      ..addSlots(today.addDays(1), times, staffIds: [ids.sara]);
    await start(tester, size: const Size(320, 568));
    await openTimes(tester, 'Dr. Sara');
    await tapOn(tester, day(today.addDays(1), 'has free times'));
    await tester.drag(find.text('Morning'), const Offset(0, -300));
    await tester.pumpAndSettle();
    String page() => [
      for (final node in tester.semantics.simulatedAccessibilityTraversal())
        '${node.id} ${node.label}',
    ].join('\n');
    final spoken = page();
    expect(spoken, contains('9:00 AM'));
    final position = tester.getTopLeft(find.text('Afternoon'));
    final requests = backend.requests.length;
    await minute(tester);
    expect(backend.requests.length, greaterThan(requests));
    expect(tester.getTopLeft(find.text('Afternoon')), position);
    expect(find.text('Tue 5 Jan 2027'), findsOneWidget);
    expect(page(), spoken);
    semantics.dispose();
  });

  testWidgets('an update that fails is explained once', (tester) async {
    onlyTime('09:00');
    await start(tester);
    await openTimes(tester, 'Dr. Sara');
    final message = find.textContaining('What you see may be old');
    backend.offline = true;
    await tester.pump(TimesScreen.updateInterval);
    await tester.pump(const Duration(seconds: 1));
    expect(message, findsOneWidget);
    await tester.pump(const Duration(seconds: 15));
    await tester.pumpAndSettle();
    expect(message, findsNothing);
    await minute(tester);
    expect(message, findsNothing);
  });

  testWidgets('a changed price and length reach the page and the summary', (
    tester,
  ) async {
    onlyTime('09:00');
    await start(tester);
    await openTimes(tester, 'Dr. Sara');
    practice.services.single
      ..['priceCents'] = 990000
      ..['durationMin'] = 45;
    practice.details!
      ..['currency'] = 'USD'
      ..['timezone'] = 'Asia/Dubai';
    await tapOn(tester, find.byTooltip('Refresh times'));
    expect(find.text('Cleaning, 45 min, with Dr. Sara'), findsOneWidget);
    expect(find.textContaining('shown in Dubai time'), findsOneWidget);
    await tapText(tester, '9:00 AM');
    expect(find.text('45 min'), findsOneWidget);
    expect(find.text('USD 9,900'), findsOneWidget);
    expect(find.text('9:00 AM, Dubai time'), findsOneWidget);
  });

  testWidgets('days that failed to load are not called loading', (
    tester,
  ) async {
    practice.addSlots(today, ['09:00'], staffIds: [ids.sara]);
    await start(tester);
    await openTimes(tester, 'Dr. Sara');
    backend.offline = true;
    await tapOn(tester, find.byTooltip('Later days'));
    await tapOn(tester, find.byTooltip('Later days'));
    expect(day(today.addDays(14), 'not loaded'), findsOneWidget);
    expect(day(today.addDays(14), 'loading'), findsNothing);
  });

  testWidgets('pull down also works in the empty space below', (tester) async {
    onlyTime('09:00');
    await start(tester, size: const Size(390, 844));
    await tapText(tester, 'Bright Dental');
    final requests = backend.requests.length;
    await tester.flingFrom(const Offset(195, 600), const Offset(0, 240), 1000);
    await tester.pumpAndSettle();
    expect(backend.requests.length, greaterThan(requests));
  });

  testWidgets('system Back from a gone practice also updates the list', (
    tester,
  ) async {
    await start(tester);
    practice.hours.clear();
    await tapText(tester, 'Bright Dental');
    expect(find.text('This practice is not available'), findsOneWidget);
    await back(tester);
    expect(find.text('No dentists yet'), findsOneWidget);
  });

  testWidgets('also when the practice was opened with a code', (tester) async {
    await start(tester);
    await tapText(tester, 'Have a code?');
    await tester.enterText(find.byType(TextField), 'abc234');
    await tapText(tester, 'Find practice');
    practice.hours.clear();
    await tester.fling(
      find.text('Choose a service'),
      const Offset(0, 400),
      1000,
    );
    await tester.pumpAndSettle();
    expect(find.text('This practice is not available'), findsOneWidget);
    await back(tester);
    expect(find.text('No dentists yet'), findsOneWidget);
  });

  testWidgets('system Back from gone times shows who is still there', (
    tester,
  ) async {
    await start(tester);
    await tapText(tester, 'Bright Dental');
    await tapText(tester, 'Cleaning');
    practice.hours.remove(ids.sara);
    await tapText(tester, 'Dr. Sara');
    await back(tester);
    expect(find.text('Dr. Ali'), findsOneWidget);
    expect(find.text('Dr. Sara'), findsNothing);
  });

  testWidgets('a 429 says to wait, and only Try again asks again', (
    tester,
  ) async {
    final limited = FakeBackend.error(429, 'RATE_LIMITED');
    final message = find.textContaining('wait a few minutes and try again');
    practice.addSlots(today, ['09:00'], staffIds: [ids.sara]);
    backend.intercept = (request) =>
        request.url.path.startsWith('/api/practices') ? limited : null;
    await start(tester);
    expect(message, findsOneWidget);
    var requests = backend.requests.length;
    await tester.pump(const Duration(minutes: 2));
    expect(backend.requests, hasLength(requests));

    backend.intercept = null;
    await tapText(tester, 'Try again');
    await openTimes(tester, 'Dr. Sara');

    // The times stay when a refresh is refused.
    backend.forced = limited;
    await tapOn(tester, find.byTooltip('Refresh times'));
    expect(message, findsOneWidget);
    expect(find.text('9:00 AM'), findsOneWidget);
    backend.forced = null;
    requests = backend.requests.length;
    await tapText(tester, 'Try again');
    expect(backend.requests, hasLength(requests + 2));
    expect(message, findsNothing);
  });

  testWidgets('a 429 for a code keeps the code', (tester) async {
    await start(tester);
    await tapText(tester, 'Have a code?');
    await tester.enterText(find.byType(TextField), 'abc234');
    backend.forced = FakeBackend.error(429, 'RATE_LIMITED');
    await tapText(tester, 'Find practice');
    expect(
      find.textContaining('wait a few minutes and try again'),
      findsOneWidget,
    );
    backend.forced = null;
    await tapText(tester, 'Find practice');
    expect(find.text('Choose a service'), findsOneWidget);
  });

  testWidgets('search explains no results, many results and errors', (
    tester,
  ) async {
    for (var i = 0; i < 50; i++) {
      backend.businessOf('$i@example.com').setUpBookable(name: 'Clinic $i');
    }
    await start(tester);
    expect(find.textContaining('Showing the first 50'), findsOneWidget);
    await type(tester, 'nowhere');
    expect(find.textContaining('Nothing matches "nowhere"'), findsOneWidget);
    expect(find.text('Enter a code'), findsOneWidget);
    backend.offline = true;
    await type(tester, 'bright');
    expect(find.textContaining('could not reach BookEasy'), findsOneWidget);
    backend.offline = false;
    await tapText(tester, 'Try again');
    expect(find.text('Bright Dental'), findsOneWidget);
    await tapOn(tester, find.byTooltip('Clear search'));
    expect(find.textContaining('Showing the first 50'), findsOneWidget);
  });

  testWidgets('a code opens the practice', (tester) async {
    await start(tester);
    await tapText(tester, 'Have a code?');
    final requests = backend.requests.length;
    await tester.enterText(find.byType(TextField), 'abc10');
    await tapText(tester, 'Find practice');
    expect(find.textContaining('It never has 0, 1'), findsOneWidget);
    expect(backend.requests, hasLength(requests));

    await tester.enterText(find.byType(TextField), 'zzz-999');
    await tapText(tester, 'Find practice');
    expect(find.textContaining('has this code'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'abc 2-34');
    await tapText(tester, 'Find practice');
    expect(find.text('Choose a service'), findsOneWidget);
    expect(backend.log.last, 'GET /practices/by-code/ABC234');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Find a dentist'), findsOneWidget);
  });

  testWidgets('a practice that is gone leads back to a new list', (
    tester,
  ) async {
    await start(tester);
    practice.hours.clear();
    await tapText(tester, 'Bright Dental');
    expect(find.text('This practice is not available'), findsOneWidget);
    expect(find.text('Try again'), findsNothing);
    await tapText(tester, 'Find another dentist');
    expect(find.text('No dentists yet'), findsOneWidget);
  });

  testWidgets('a staff member who is gone leads back to the practice', (
    tester,
  ) async {
    await start(tester);
    await tapText(tester, 'Bright Dental');
    await tapText(tester, 'Cleaning');
    practice.hours.remove(ids.sara);
    await tapText(tester, 'Dr. Sara');
    expect(find.textContaining('Dr. Sara may not offer'), findsOneWidget);
    await tapText(tester, 'Back to the practice');
    expect(find.text('Choose a service'), findsOneWidget);
    await tapText(tester, 'Cleaning');
    expect(find.text('Dr. Sara'), findsNothing);
    expect(find.text('Dr. Ali'), findsOneWidget);
  });

  testWidgets('a service that is gone leads back to the practice', (
    tester,
  ) async {
    final other = practice.addService('Whitening');
    practice.staff.last['serviceIds'] = [ids.service, other];
    await start(tester);
    await tapText(tester, 'Bright Dental');
    await tapText(tester, 'Whitening');
    practice.staff.last['serviceIds'] = [ids.service];
    await tapText(tester, 'Anyone available');
    expect(find.text('This service is not available any more'), findsOneWidget);
    await tapText(tester, 'Back to the practice');
    expect(find.text('Cleaning'), findsOneWidget);
    expect(find.text('Whitening'), findsNothing);
  });

  testWidgets('an expired login deep inside goes to log in', (tester) async {
    await start(tester);
    await tapText(tester, 'Bright Dental');
    await tapText(tester, 'Cleaning');
    backend.forced = FakeBackend.error(401, 'SESSION_EXPIRED');
    await tapText(tester, 'Anyone available');
    expect(find.textContaining('Your login has expired'), findsOneWidget);
    expect(find.text('Choose a time'), findsNothing);
  });

  testWidgets('the days work with the keyboard and a screen reader', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    practice
      ..addSlots(today, ['09:00'], staffIds: [ids.sara])
      ..addSlots(today.addDays(1), ['10:00'], staffIds: [ids.sara]);
    await start(tester);
    await openTimes(tester, 'Dr. Sara');
    tester.semantics.tap(
      find.semantics.byLabel('${today.addDays(1).label}, has free times'),
    );
    await tester.pumpAndSettle();
    expect(find.text('10:00 AM'), findsOneWidget);
    expect(
      tester.getSemantics(day(today.addDays(1), 'has free times')),
      isSemantics(isButton: true, isSelected: true, hasTapAction: true),
    );
    Focus.of(tester.element(find.text('4'))).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('9:00 AM'), findsOneWidget);
    semantics.dispose();
  });

  // Any overflow fails the test by itself.
  for (final (size, scale) in const [
    (Size(320, 568), 1.0),
    (Size(320, 568), 2.0),
    (Size(1280, 500), 2.0),
    (Size(1280, 800), 1.0),
  ]) {
    testWidgets('every customer page fits and is labelled at '
        '${size.width.toInt()} wide, text x$scale', (tester) async {
      final semantics = tester.ensureSemantics();
      Future<void> check() async {
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
      }

      practice.addSlots(
        today,
        ['09:00', '09:15', '12:00', '17:15'],
        staffIds: [ids.ali, ids.sara],
      );
      await start(tester, size: size, textScale: scale);
      await check();
      await tapText(tester, 'Have a code?');
      await tapText(tester, 'Find practice');
      await check();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tapText(tester, 'Bright Dental');
      await check();
      await tapText(tester, 'Cleaning');
      await check();
      await tapText(tester, 'Anyone available');
      await check();
      await tapOn(tester, day(today.addDays(1), 'no free times'));
      await check();
      await tapOn(tester, day(today, 'has free times'));
      await tapText(tester, '9:15 AM');
      await check();
      semantics.dispose();
    });
  }
}
