import 'dart:async';
import 'dart:convert';

import 'package:bookeasy/api/api_error_code.dart';
import 'package:bookeasy/app.dart';
import 'package:bookeasy/business/business_validators.dart';
import 'package:bookeasy/error_messages.dart';
import 'package:bookeasy/models/plain_date.dart';
import 'package:bookeasy/screens/owner/calendar_section.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import 'support/fake_backend.dart';
import 'support/fake_business.dart';

/// A Monday.
const today = PlainDate(2027, 1, 4);
const owner = 'owner@example.com';

void main() {
  late FakeBackend backend;
  late FakeBusiness practice;
  late ({String service, String sara, String ali}) ids;

  setUp(() {
    backend = FakeBackend()..addUser(email: owner, role: 'owner');
    practice = backend.businessOf(owner);
    ids = practice.setUpBookable();
    // 10:10 in Karachi.
    practice.now = DateTime.utc(2027, 1, 4, 5, 10);
    practice
      ..addSlots(today, ['10:00', '15:00'], staffIds: [ids.sara])
      ..addSlots(today.addDays(8), ['11:00'], staffIds: [ids.sara, ids.ali]);
  });

  Json add({
    String time = '15:00',
    PlainDate date = today,
    String status = 'booked',
    bool byAli = false,
    String? guest = 'Omar',
    String? phone = '0300 1234567',
  }) {
    final starts = DateTime.parse('${date}T$time:00+05:00');
    String utc(DateTime value) =>
        value.toIso8601String().replaceFirst('.000Z', 'Z');
    final appointment = <String, Object?>{
      'id': 'a${practice.appointments.length + 1}',
      'requestId': 'old-${practice.appointments.length}',
      if (guest == null)
        'customer': 'sara@example.com'
      else
        'guest': {'name': guest, 'phone': phone},
      'status': status,
      'startsAt': utc(starts),
      'endsAt': utc(starts.add(const Duration(minutes: 30))),
      'date': '$date',
      'startTime': time,
      'durationMin': 30,
      'priceCents': 250000,
      'currency': 'PKR',
      'service': {'id': ids.service, 'name': 'Cleaning'},
      'staff': byAli
          ? {'id': ids.ali, 'name': 'Dr. Ali'}
          : {'id': ids.sara, 'name': 'Dr. Sara'},
    };
    practice.appointments.add(appointment);
    return appointment;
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

  Future<void> back(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
  }

  Finder person(String name) => find.textContaining(name);
  Finder dayWith(PlainDate date, String mark) =>
      find.bySemanticsLabel(RegExp('^${date.label}, .*$mark'));
  Iterable<http.Request> sent(String method, String end) => backend.requests
      .where((item) => item.method == method && item.url.path.endsWith(end));
  Json bodyOf(http.Request request) => jsonDecode(request.body) as Json;

  group('the calendar', () {
    testWidgets('opens first, on today', (tester) async {
      add();
      add(time: '09:00', guest: null, byAli: true);
      add(time: '12:00', guest: 'Zed', status: 'cancelled');
      await start(tester);
      expect(find.text('Today, ${today.label}'), findsOneWidget);
      expect(find.text('3:00 PM to 3:30 PM\nOmar'), findsOneWidget);
      expect(find.text('9:00 AM to 9:30 AM\nSara'), findsOneWidget);
      expect(
        find.text('Cleaning with Dr. Ali\nOver: completed or no-show?'),
        findsOneWidget,
      );
      expect(
        tester.getTopLeft(person('\nSara')).dy,
        lessThan(tester.getTopLeft(person('Omar')).dy),
      );
      // Cancelled ones come last, whatever their time.
      expect(
        tester.getTopLeft(person('Zed')).dy,
        greaterThan(tester.getTopLeft(person('Omar')).dy),
      );
      expect(dayWith(today, '2 appointments'), findsOneWidget);
      expect(dayWith(today.addDays(1), 'no appointments'), findsOneWidget);
    }, semanticsEnabled: true);

    testWidgets('waits behind the set-up while nothing can be booked', (
      tester,
    ) async {
      practice.hours.clear();
      await start(tester);
      expect(find.byTooltip('Remove Cleaning'), findsOneWidget);
      await tapText(tester, 'Calendar');
      expect(find.text('Nothing booked'), findsOneWidget);
      await tapText(tester, 'Add booking');
      expect(find.text('Nothing can be booked yet'), findsOneWidget);
      await tapText(tester, 'See what is missing');
      expect(
        find.text('Customers cannot find your practice yet'),
        findsOneWidget,
      );
    });

    testWidgets('moves between days and weeks, and back to today', (
      tester,
    ) async {
      add(date: today.addDays(2), guest: 'Wednesday');
      add(date: today.addDays(7), guest: 'Next');
      await start(tester);
      await tapOn(tester, dayWith(today.addDays(2), '1 appointment'));
      expect(person('Wednesday'), findsOneWidget);
      expect(sent('GET', '/appointments'), hasLength(1));

      await tapOn(tester, find.byTooltip('Week after'));
      expect(find.text('11 Jan to 17 Jan 2027'), findsOneWidget);
      expect(find.text('Nothing booked'), findsOneWidget);
      await tapOn(tester, dayWith(today.addDays(7), '1 appointment'));
      expect(person('Next'), findsOneWidget);

      await tapText(tester, 'Today');
      expect(find.text('Today, ${today.label}'), findsOneWidget);
      await tapOn(tester, find.byTooltip('Week before'));
      expect(find.text('28 Dec to 3 Jan 2027'), findsOneWidget);
    }, semanticsEnabled: true);

    testWidgets('an older week never replaces the chosen one', (tester) async {
      add(date: today.addDays(-7), guest: 'Before');
      await start(tester);
      final slow = backend.hold = Completer<void>();
      await tester.tap(find.byTooltip('Week after'));
      await tester.pump();
      backend.hold = null;
      await tapText(tester, 'Today');
      slow.complete();
      await tester.pumpAndSettle();
      expect(find.text('Today, ${today.label}'), findsOneWidget);
      expect(find.text('Nothing booked'), findsOneWidget);
    });

    testWidgets('shows a week, and opens a day from it', (tester) async {
      add();
      add(date: today.addDays(3), guest: 'Thursday');
      add(date: today.addDays(3), guest: 'Zed', status: 'cancelled');
      await start(tester);
      await tapText(tester, 'Week');
      expect(person('Omar'), findsOneWidget);
      expect(person('Thursday'), findsOneWidget);
      expect(person('Zed'), findsNothing);
      expect(find.text('Nothing booked'), findsNWidgets(5));
      await tapText(tester, today.addDays(3).label);
      expect(person('Omar'), findsNothing);
      expect(person('Zed'), findsOneWidget);
    });

    testWidgets('shows seven columns on a wide window', (tester) async {
      add();
      add(date: today.addDays(6), guest: 'Sunday');
      await start(tester, size: const Size(1280, 800));
      await tapText(tester, 'Week');
      expect(
        tester.getTopLeft(find.text('Omar')).dy,
        tester.getTopLeft(find.text('Sunday')).dy,
      );
      await tapText(tester, 'Sunday');
      expect(find.text('Reschedule'), findsOneWidget);
    });

    testWidgets('can show one staff member', (tester) async {
      add();
      add(guest: 'Bilal', byAli: true);
      await start(tester);
      await tapOn(tester, find.byType(DropdownMenu<String?>));
      await tapOn(tester, find.text('Dr. Ali').last);
      expect(person('Bilal'), findsOneWidget);
      expect(person('Omar'), findsNothing);
      expect(dayWith(today, '1 appointment'), findsOneWidget);
    }, semanticsEnabled: true);

    testWidgets('shows new bookings by itself', (tester) async {
      await start(tester);
      add();
      await tester.pump(CalendarSection.updateInterval);
      await tester.pumpAndSettle();
      expect(person('Omar'), findsOneWidget);
    });

    testWidgets('goes to the new day at midnight', (tester) async {
      await start(tester);
      practice.today = today.addDays(7);
      await tester.pump(CalendarSection.updateInterval);
      await tester.pumpAndSettle();
      expect(find.text('Today, ${today.addDays(7).label}'), findsOneWidget);
      expect(find.text('11 Jan to 17 Jan 2027'), findsOneWidget);
    });

    testWidgets('a week that does not load can be tried again', (tester) async {
      await start(tester);
      backend.offline = true;
      await tapOn(tester, find.byTooltip('Week after'));
      expect(find.text('Try again'), findsOneWidget);
      expect(find.text('Nothing booked'), findsNothing);
      backend.offline = false;
      await tapText(tester, 'Try again');
      expect(find.text('Nothing booked'), findsOneWidget);
      expect(find.text('11 Jan to 17 Jan 2027'), findsOneWidget);
    });
  });

  group('one appointment', () {
    testWidgets('shows how to reach the customer', (tester) async {
      add(guest: null);
      await start(tester);
      await tapOn(tester, person('\nSara'));
      expect(find.textContaining('sara@example.com'), findsOneWidget);
      expect(find.textContaining('The customer, in the app'), findsOneWidget);
      expect(find.textContaining('Phone'), findsNothing);
      // It has not started.
      expect(find.text('Completed'), findsNothing);
      expect(find.text('No-show'), findsNothing);
    });

    testWidgets('the buttons are on the first screen of a phone', (
      tester,
    ) async {
      add(time: '09:00');
      await start(tester);
      await tapOn(tester, person('Omar'));
      expect(tester.getBottomLeft(find.text('No-show')).dy, lessThan(800));
    });

    testWidgets('is completed, undone, and a no-show', (tester) async {
      final appointment = add(time: '09:00');
      await start(tester);
      await tapOn(tester, person('Omar'));
      expect(find.text('Did Omar come?'), findsOneWidget);
      await tapText(tester, 'Completed');
      expect(appointment['status'], 'completed');
      expect(find.text('Reschedule'), findsNothing);
      await tapText(tester, 'Undo');
      expect(appointment['status'], 'booked');
      await tapText(tester, 'No-show');
      expect(appointment['status'], 'no_show');
      await back(tester);
      expect(find.text('Cleaning with Dr. Sara\nNo-show'), findsOneWidget);
    });

    testWidgets('can be marked as soon as it starts', (tester) async {
      add();
      await start(tester);
      await tapOn(tester, person('Omar'));
      expect(find.text('Completed'), findsNothing);
      practice.now = DateTime.utc(2027, 1, 4, 10);
      await tester.pump(const Duration(minutes: 1));
      await tester.pumpAndSettle();
      expect(find.text('Completed'), findsOneWidget);
    });

    testWidgets('a lost answer to a mark is checked', (tester) async {
      final appointment = add(time: '09:00');
      await start(tester);
      await tapOn(tester, person('Omar'));
      backend.loseAnswer = (request) => request.method == 'PUT';
      await tapText(tester, 'Completed');
      expect(appointment['status'], 'completed');
      expect(find.text('Undo'), findsOneWidget);
      expect(find.byType(FilledButton), findsNothing);
    });

    testWidgets('one the customer just cancelled cannot be marked', (
      tester,
    ) async {
      final appointment = add(time: '09:00');
      await start(tester);
      await tapOn(tester, person('Omar'));
      appointment['status'] = 'cancelled';
      await tapText(tester, 'Completed');
      expect(
        find.textContaining(codeMessage(ApiErrorCode.appointmentClosed)),
        findsOneWidget,
      );
      expect(find.text('Completed'), findsNothing);
      expect(find.text('Cancel appointment'), findsNothing);
    });

    testWidgets('is cancelled, also after it started', (tester) async {
      final appointment = add(time: '10:00');
      await start(tester);
      await tapOn(tester, person('Omar'));
      await tapText(tester, 'Cancel appointment');
      expect(find.textContaining('0300 1234567'), findsWidgets);
      await tapText(tester, 'Keep it');
      expect(appointment['status'], 'booked');
      await tapText(tester, 'Cancel appointment');
      await tapOn(tester, find.text('Cancel appointment').last);
      expect(appointment['status'], 'cancelled');
      expect(find.text('The appointment was cancelled.'), findsOneWidget);
      expect(find.text('Reschedule'), findsNothing);
    });

    testWidgets('is moved without the 24-hour rule', (tester) async {
      final appointment = add(time: '10:00');
      await start(tester);
      await tapOn(tester, person('Omar'));
      await tapText(tester, 'Reschedule');
      expect(find.textContaining('The time now: '), findsOneWidget);
      await tapText(tester, '3:00 PM');
      expect(find.textContaining('24 hours'), findsNothing);
      await tapText(tester, 'Move appointment');
      expect(appointment['startTime'], '15:00');
      expect(
        find.textContaining('please do it yourself: 0300 1234567'),
        findsOneWidget,
      );
      expect(find.textContaining('3:00 PM to 3:30 PM'), findsOneWidget);
    });

    testWidgets('says so when there is no way to reach a guest', (
      tester,
    ) async {
      add(phone: null);
      await start(tester);
      await tapOn(tester, person('Omar'));
      await tapText(tester, 'Cancel appointment');
      expect(find.textContaining('BookEasy cannot tell Omar'), findsOneWidget);
    });
  });

  group('telling the customer', () {
    testWidgets('BookEasy does it after a move', (tester) async {
      final appointment = add(time: '12:00', guest: null);
      await start(tester);
      await tapOn(tester, person('\nSara'));
      expect(find.text('Customer told'), findsNothing);
      await tapText(tester, 'Reschedule');
      await tapText(tester, '3:00 PM');
      await tapText(tester, 'Move appointment');
      expect(
        find.text(
          'The appointment was moved. BookEasy will tell Sara by email.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('is on its way'), findsOneWidget);
      // The page notices by itself that it went out.
      appointment['notice'] = 'sent';
      await tester.pump(const Duration(minutes: 1));
      await tester.pumpAndSettle();
      expect(find.text('Email about your change was sent'), findsOneWidget);
    });

    testWidgets('BookEasy does it after cancelling', (tester) async {
      add(guest: null);
      await start(tester);
      await tapOn(tester, person('\nSara'));
      await tapText(tester, 'Cancel appointment');
      expect(
        find.textContaining('BookEasy will tell Sara by email.'),
        findsOneWidget,
      );
      await tapOn(tester, find.text('Cancel appointment').last);
      expect(find.textContaining('is on its way'), findsOneWidget);
    });

    testWidgets('the owner has to when the email is not confirmed', (
      tester,
    ) async {
      backend.businessOf(owner).customersGetEmails = false;
      add(guest: null);
      await start(tester);
      await tapOn(tester, person('\nSara'));
      await tapText(tester, 'Cancel appointment');
      expect(find.textContaining('please do it yourself: '), findsOneWidget);
      await tapOn(tester, find.text('Cancel appointment').last);
      expect(find.text('Customer told'), findsNothing);
    });

    testWidgets('not about a visit that has begun', (tester) async {
      add(time: '10:00', guest: null);
      await start(tester);
      await tapOn(tester, person('\nSara'));
      await tapText(tester, 'Cancel appointment');
      expect(
        find.textContaining('please do it yourself: sara@example.com'),
        findsOneWidget,
      );
    });

    testWidgets('the owner sees that an email failed', (tester) async {
      add(guest: null, status: 'cancelled')['notice'] = 'failed';
      await start(tester);
      await tapOn(tester, person('\nSara'));
      expect(find.textContaining('could not be sent'), findsNWidgets(2));
      expect(find.textContaining('may not know'), findsOneWidget);
    });
  });

  group('adding a booking', () {
    Finder field(String label) => find.widgetWithText(TextFormField, label);

    Future<void> openTimes(WidgetTester tester, {String phone = ''}) async {
      await tapText(tester, 'Add booking');
      await tester.enterText(field('Name'), ' Omar ');
      await tester.enterText(field('Phone (optional)'), phone);
      await tapText(tester, 'Choose a time');
    }

    Future<void> confirm(WidgetTester tester) =>
        tapOn(tester, find.widgetWithText(FilledButton, 'Add booking'));

    testWidgets('checks the name and phone', (tester) async {
      await start(tester);
      await tapText(tester, 'Add booking');
      await tester.enterText(field('Phone (optional)'), 'call him');
      await tapText(tester, 'Choose a time');
      expect(find.text('Enter a name'), findsOneWidget);
      expect(find.textContaining('or leave it empty'), findsOneWidget);
      expect(sent('GET', '/slots'), isEmpty);
    });

    testWidgets('a walk-in gets a time that has just begun', (tester) async {
      await start(tester);
      await openTimes(tester, phone: '+92 300-1234567');
      await tapText(tester, '10:00 AM');
      expect(find.textContaining('24 hours'), findsNothing);
      expect(find.text('Omar'), findsOneWidget);
      await confirm(tester);
      expect(bodyOf(sent('POST', '/appointments').single), {
        'requestId': anything,
        'serviceId': ids.service,
        'staffId': null,
        'startsAt': '2027-01-04T05:00:00Z',
        'priceCents': 250000,
        'currency': 'PKR',
        'durationMin': 30,
        'guestName': 'Omar',
        'guestPhone': '+92 300-1234567',
      });
      expect(find.text('10:00 AM to 10:30 AM\nOmar'), findsOneWidget);
      expect(find.textContaining('Booked.'), findsOneWidget);
    });

    testWidgets('the calendar opens on the day of the booking', (tester) async {
      await start(tester);
      await openTimes(tester);
      await tapOn(tester, find.byTooltip('Later days'));
      await tapOn(tester, dayWith(today.addDays(8), 'has free times'));
      await tapText(tester, '11:00 AM');
      await confirm(tester);
      expect(bodyOf(sent('POST', '/appointments').single)['guestPhone'], null);
      expect(find.text(today.addDays(8).label), findsOneWidget);
      expect(find.text('11:00 AM to 11:30 AM\nOmar'), findsOneWidget);
    }, semanticsEnabled: true);

    testWidgets('a lost answer never books twice', (tester) async {
      await start(tester);
      await openTimes(tester);
      await tapText(tester, '3:00 PM');
      backend.loseAnswer = (request) => request.method == 'POST';
      await confirm(tester);
      expect(find.textContaining('may be booked'), findsOneWidget);
      expect(find.textContaining('look in the calendar'), findsOneWidget);
      await back(tester);
      expect(find.text(maybeAddedMessage), findsOneWidget);
      await tapText(tester, 'Stay here');
      backend.loseAnswer = null;
      await tapText(tester, 'Try again');
      expect(practice.appointments, hasLength(1));
      expect(
        sent(
          'POST',
          '/appointments',
        ).map((item) => bodyOf(item)['requestId']).toSet(),
        hasLength(1),
      );
      expect(find.textContaining('Booked.'), findsOneWidget);
    });

    testWidgets('the next guest at the same time is another booking', (
      tester,
    ) async {
      await start(tester);
      await openTimes(tester);
      await tapText(tester, '3:00 PM');
      backend.loseAnswer = (request) => request.method == 'POST';
      await confirm(tester);
      backend.loseAnswer = null;
      await tapText(tester, 'Back to the calendar');
      practice.appointments.clear();

      await tapText(tester, 'Add booking');
      await tester.enterText(field('Name'), 'Bilal');
      await tapText(tester, 'Choose a time');
      await tapText(tester, '3:00 PM');
      await confirm(tester);
      expect(
        sent(
          'POST',
          '/appointments',
        ).map((item) => bodyOf(item)['requestId']).toSet(),
        hasLength(2),
      );
      expect(person('Bilal'), findsWidgets);
    });

    testWidgets('a time that was just taken leads back to the times', (
      tester,
    ) async {
      await start(tester);
      await openTimes(tester);
      await tapText(tester, '3:00 PM');
      add();
      await confirm(tester);
      expect(find.text(codeMessage(ApiErrorCode.slotTaken)), findsOneWidget);
      expect(find.text('3:00 PM'), findsNothing);
      expect(find.text('10:00 AM'), findsOneWidget);
    });

    testWidgets('a new price is shown before it is agreed', (tester) async {
      await start(tester);
      await openTimes(tester);
      await tapText(tester, '3:00 PM');
      practice.services.single['priceCents'] = 300000;
      await confirm(tester);
      expect(practice.appointments, isEmpty);
      expect(find.textContaining('PKR 3,000'), findsWidgets);
      await confirm(tester);
      expect(practice.appointments.single['priceCents'], 300000);
    });
  });

  for (final (size, scale) in const [
    (Size(320, 568), 1.0),
    (Size(320, 568), 2.0),
    (Size(1280, 500), 2.0),
  ]) {
    testWidgets('every calendar page fits and is labelled at '
        '${size.width.toInt()} wide, text x$scale', (tester) async {
      final semantics = tester.ensureSemantics();
      Future<void> check() async {
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
      }

      add(time: '09:00', guest: 'Muhammad Abdurrahman Khan');
      add(status: 'cancelled');
      await start(tester, size: size, textScale: scale);
      await check();
      await tapText(tester, 'Week');
      await check();
      await tapOn(tester, person('Muhammad'));
      await check();
      await tapText(tester, 'Reschedule');
      await check();
      await back(tester);
      await tapText(tester, 'Cancel appointment');
      await check();
      await tapText(tester, 'Keep it');
      await back(tester);
      await tapText(tester, 'Add booking');
      await check();
      await tester.enterText(find.byType(TextFormField).first, 'Omar');
      await tester.pumpAndSettle(); // Typing scrolls to the field first.
      await tapText(tester, 'Choose a time');
      await tapText(tester, '3:00 PM');
      await check();
      semantics.dispose();
    });
  }

  test('phone numbers follow the rules of the server', () {
    for (final good in ['', ' ', '03001', '+92 (300) 123-4567', '021/123.45']) {
      expect(validatePhone(good), isNull, reason: good);
    }
    for (final bad in ['1234', 'abc12345', '1' * 31, '+-(). /']) {
      expect(validatePhone(bad), isNotNull, reason: bad);
    }
  });
}
