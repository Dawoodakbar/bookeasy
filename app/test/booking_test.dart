import 'dart:async';
import 'dart:convert';

import 'package:bookeasy/api/api_error_code.dart';
import 'package:bookeasy/api/appointments_api.dart';
import 'package:bookeasy/api/session_client.dart';
import 'package:bookeasy/app.dart';
import 'package:bookeasy/error_messages.dart';
import 'package:bookeasy/logic/uuid.dart';
import 'package:bookeasy/models/appointment.dart';
import 'package:bookeasy/models/plain_date.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import 'support/fake_backend.dart';
import 'support/fake_business.dart';

const today = PlainDate(2027, 1, 4);
const customer = 'sara@example.com';
const owner = 'owner@example.com';

void main() {
  late FakeBackend backend;
  late FakeBusiness practice;
  late ({String service, String sara, String ali}) ids;

  /// Far enough away to be changed later.
  final day = today.addDays(3);

  setUp(() {
    backend = FakeBackend()..addUser();
    practice = backend.businessOf(owner);
    ids = practice.setUpBookable();
    practice
      ..addSlots(today, ['09:00'], staffIds: [ids.sara])
      ..addSlots(day, ['09:00', '10:00', '11:00'], staffIds: [ids.sara])
      ..addSlots(day, ['14:00'], staffIds: [ids.ali]);
  });

  Future<void> start(
    WidgetTester tester, {
    String email = customer,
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
          FakeTokenStore(FakeBackend.tokenFor(email)),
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

  Finder on(PlainDate date) =>
      find.bySemanticsLabel(RegExp('^${date.label}, .*free times'));

  Future<void> openTimes(WidgetTester tester, [String who = 'Dr. Sara']) async {
    await tapText(tester, 'Bright Dental');
    await tapText(tester, 'Cleaning');
    await tapText(tester, who);
    await tapOn(tester, on(day));
  }

  Future<void> choose(
    WidgetTester tester, {
    String who = 'Dr. Sara',
    String time = '9:00 AM',
  }) async {
    await openTimes(tester, who);
    await tapText(tester, time);
  }

  Future<void> book(WidgetTester tester) => tapText(tester, 'Book appointment');

  Iterable<http.Request> sent(String method, [String end = '']) =>
      backend.requests.where(
        (request) =>
            request.method == method &&
            request.url.path.startsWith('/api/appointments') &&
            request.url.path.endsWith(end),
      );
  List<Object?> requestIds() => [
    for (final request in sent('POST'))
      (jsonDecode(request.body) as Map)['requestId'],
  ];

  /// An appointment made before the test, on [day] by default.
  Json addAppointment({
    String time = '09:00',
    PlainDate? date,
    String status = 'booked',
    String email = customer,
    String offset = '+05:00',
    String id = '',
  }) {
    final on = date ?? day;
    final starts = DateTime.parse('${on}T$time:00$offset');
    String utc(DateTime value) =>
        value.toIso8601String().replaceFirst('.000Z', 'Z');
    final appointment = <String, Object?>{
      'id': id.isEmpty ? 'a${practice.appointments.length + 1}' : id,
      'requestId': 'old-${practice.appointments.length}',
      'customer': email,
      'status': status,
      'startsAt': utc(starts),
      'endsAt': utc(starts.add(const Duration(minutes: 30))),
      'date': '$on',
      'startTime': time,
      'durationMin': 30,
      'priceCents': 250000,
      'currency': 'PKR',
      'service': {'id': ids.service, 'name': 'Cleaning'},
      'staff': {'id': ids.sara, 'name': 'Dr. Sara'},
    };
    practice.appointments.add(appointment);
    return appointment;
  }

  Future<void> openAppointment(WidgetTester tester, [String? title]) async {
    await start(tester);
    await tapText(tester, 'My appointments');
    await tapText(tester, title ?? '${day.label}, 9:00 AM');
  }

  Future<void> resume(WidgetTester tester) async {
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
  }

  test('a request ID is a random version 4 UUID', () {
    final made = {for (var i = 0; i < 200; i++) newUuid()};
    expect(made, hasLength(200));
    final valid = RegExp(
      r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
    );
    expect(made, everyElement(matches(valid)));
  });

  test('requests match docs/api.md', () async {
    final api = AppointmentsApi(
      SessionClient(
        backend.client,
        token: FakeBackend.tokenFor(customer),
        onError: (_) {},
      ),
    );
    Object? body() => jsonDecode(backend.requests.last.body);
    final startsAt = DateTime.utc(2027, 1, 7, 4);
    final made = await api.book(
      requestId: 'r1',
      practiceId: practice.details!['id']! as String,
      serviceId: ids.service,
      staffId: null,
      startsAt: startsAt,
      priceCents: 250000,
      currency: 'PKR',
      durationMin: 30,
    );
    expect(body(), {
      'requestId': 'r1',
      'practiceId': practice.details!['id'],
      'serviceId': ids.service,
      'staffId': null,
      'startsAt': '2027-01-07T04:00:00Z',
      'priceCents': 250000,
      'currency': 'PKR',
      'durationMin': 30,
    });
    expect(made.status, AppointmentStatus.booked);
    expect(made.changeUntil, DateTime.utc(2027, 1, 6, 4));
    expect((await api.list()).upcoming.single.id, made.id);
    await api.slots(made.id, staffId: null, from: null, days: 7);
    expect(backend.requests.last.url.queryParameters, {'days': '7'});
    await api.slots(made.id, staffId: ids.sara, from: today, days: 14);
    expect(backend.requests.last.url.queryParameters, {
      'staffId': ids.sara,
      'from': '2027-01-04',
      'days': '14',
    });
    await api.move(
      made.id,
      staffId: null,
      startsAt: DateTime.utc(2027, 1, 7, 5),
    );
    expect(body(), {'staffId': null, 'startsAt': '2027-01-07T05:00:00Z'});
    expect((await api.cancel(made.id)).status, AppointmentStatus.cancelled);
    expect(backend.log.last, 'POST /appointments/${made.id}/cancel');
  });

  group('booking', () {
    testWidgets('books once, shows it, and Back goes home', (tester) async {
      await start(tester);
      await choose(tester);
      expect(find.textContaining('less than 24 hours'), findsNothing);
      final hold = backend.hold = Completer<void>();
      final button = find.text('Book appointment');
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.tap(button, warnIfMissed: false);
      await tester.pump();
      await tester.tap(find.text('Booking...'), warnIfMissed: false);
      // Leaving now would hide whether it worked.
      await tester.binding.handlePopRoute();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Booking...'), findsOneWidget);
      hold.complete();
      backend.hold = null;
      await tester.pumpAndSettle();
      expect(sent('POST'), hasLength(1));
      expect(practice.appointments, hasLength(1));

      expect(find.text('Your appointment is booked'), findsOneWidget);
      expect(find.text('9:00 AM, Karachi time'), findsOneWidget);
      expect(
        find.text('Wed 6 Jan 2027, 9:00 AM (24 hours before the start)'),
        findsOneWidget,
      );
      expect(
        find.text('We will remind you by email 24 hours and 2 hours before.'),
        findsOneWidget,
      );
      await back(tester);
      expect(find.text('Find a dentist'), findsOneWidget);

      await tapText(tester, 'My appointments');
      expect(find.text('Thu 7 Jan 2027, 9:00 AM'), findsOneWidget);
    });

    testWidgets('My appointments is one tap from the Booked page', (
      tester,
    ) async {
      await start(tester);
      await choose(tester);
      await book(tester);
      await tapText(tester, 'My appointments');
      expect(find.text('Upcoming'), findsOneWidget);
      await back(tester);
      expect(find.text('Find a dentist'), findsOneWidget);
    });

    testWidgets('warns first when it cannot be changed later', (tester) async {
      await start(tester);
      await openTimes(tester);
      await tapOn(tester, on(today));
      await tapText(tester, '9:00 AM');
      expect(find.text('You will not be able to change this'), findsOneWidget);
      await book(tester);
      expect(find.text('Your appointment is booked'), findsOneWidget);
      expect(find.text('It cannot be changed in the app'), findsOneWidget);
      expect(find.textContaining('before the start'), findsNothing);
    });

    testWidgets('warns when it became late while the page was open', (
      tester,
    ) async {
      await start(tester);
      await choose(tester);
      final warning = find.text('You will not be able to change this');
      // Exactly 24 hours before is still in time.
      practice.now = DateTime.utc(2027, 1, 6, 4, 0, 1);
      expect(warning, findsNothing);
      await book(tester);
      expect(warning, findsOneWidget);
      expect(sent('POST'), isEmpty);
      await book(tester);
      expect(sent('POST'), hasLength(1));
    });

    testWidgets('promises no reminder to an unconfirmed email', (tester) async {
      backend.addUser(emailConfirmed: false);
      await start(tester);
      await choose(tester);
      await book(tester);
      expect(find.textContaining('We will remind you'), findsNothing);
      expect(find.textContaining('confirm your email first'), findsOneWidget);
    });

    testWidgets('exactly 24 hours before gives no warning', (tester) async {
      practice.now = DateTime.utc(2027, 1, 6, 4);
      await start(tester);
      await choose(tester);
      await book(tester);
      expect(find.text('Your appointment is booked'), findsOneWidget);
      expect(find.text('It cannot be changed in the app'), findsNothing);
      expect(
        find.text('We will remind you by email 2 hours before.'),
        findsOneWidget,
      );
    });

    testWidgets('a lost answer may be booked, and trying again is safe', (
      tester,
    ) async {
      await start(tester);
      await choose(tester, who: 'Anyone available');
      backend.loseAnswer = (request) => request.method == 'POST';
      await book(tester);
      expect(find.textContaining('may be booked'), findsOneWidget);
      expect(find.textContaining('Nothing was booked'), findsNothing);
      expect(find.textContaining('not booked'), findsNothing);

      await tapText(tester, 'My appointments');
      expect(find.text('Thu 7 Jan 2027, 9:00 AM'), findsOneWidget);
      await back(tester);
      backend.loseAnswer = null;
      await tapText(tester, 'Try again');
      expect(find.text('Your appointment is booked'), findsOneWidget);
      expect(practice.appointments, hasLength(1));
      expect(requestIds(), hasLength(2));
      expect(requestIds().toSet(), hasLength(1));
    });

    testWidgets('leaving after a lost answer asks first', (tester) async {
      await start(tester);
      await choose(tester);
      backend.loseAnswer = (request) => request.method == 'POST';
      await book(tester);
      await back(tester);
      expect(find.text(maybeBookedMessage), findsOneWidget);
      await tapText(tester, 'Stay here');
      expect(find.text('Try again'), findsOneWidget);
      await back(tester);
      await tapText(tester, 'Leave');
      expect(find.text('Choose a time'), findsOneWidget);
    });

    testWidgets('leaving after a clear answer does not ask', (tester) async {
      await start(tester);
      await choose(tester);
      practice.services.single['priceCents'] = 990000;
      await book(tester);
      await back(tester);
      expect(find.text('Choose a time'), findsOneWidget);
    });

    testWidgets('a new currency is shown before booking', (tester) async {
      await start(tester);
      await choose(tester);
      practice.details!['currency'] = 'USD';
      await book(tester);
      expect(practice.appointments, isEmpty);
      expect(find.textContaining('It is now 30 min for USD'), findsOneWidget);
      await book(tester);
      expect(practice.appointments.single['currency'], 'USD');
    });

    testWidgets('a server error may be booked too', (tester) async {
      await start(tester);
      await choose(tester);
      backend.intercept = (request) => request.method == 'POST'
          ? FakeBackend.error(500, 'INTERNAL_ERROR')
          : null;
      await book(tester);
      expect(find.textContaining('may be booked'), findsOneWidget);
      expect(find.text('Error number: k3f9x2ab'), findsOneWidget);
    });

    testWidgets('the same choice keeps its ID, another gets a new one', (
      tester,
    ) async {
      await start(tester);
      await choose(tester);
      backend.offline = true;
      await book(tester);
      backend.offline = false;
      await back(tester);
      await tapText(tester, 'Leave');
      await tapText(tester, '10:00 AM');
      backend.offline = true;
      await book(tester);
      backend.offline = false;
      await back(tester);
      await tapText(tester, 'Leave');
      await tapText(tester, '9:00 AM');
      await book(tester);
      final [first, other, again] = requestIds();
      expect(again, first);
      expect(other, isNot(first));
      expect(practice.appointments, hasLength(1));
    });

    testWidgets('booking the same again on purpose is a new booking', (
      tester,
    ) async {
      practice.slots[day] = [];
      practice.addSlots(day, ['09:00'], staffIds: [ids.ali, ids.sara]);
      await start(tester);
      for (var child = 0; child < 2; child++) {
        await choose(tester, who: 'Anyone available');
        await book(tester);
        await tapText(tester, 'Done');
      }
      expect(practice.appointments, hasLength(2));
      expect(requestIds().toSet(), hasLength(2));
    });

    testWidgets('a lost booking that was seen in the list is finished', (
      tester,
    ) async {
      practice.slots[day] = [];
      practice.addSlots(day, ['09:00'], staffIds: [ids.ali, ids.sara]);
      await start(tester);
      await choose(tester, who: 'Anyone available');
      backend.loseAnswer = (request) => request.method == 'POST';
      await book(tester);
      backend.loseAnswer = null;
      await tapText(tester, 'My appointments');
      await back(tester);
      await back(tester);
      await tapText(tester, 'Leave');
      await tapText(tester, '9:00 AM');
      await book(tester);
      expect(practice.appointments, hasLength(2));
    });

    testWidgets('a retry shows the appointment as it is now', (tester) async {
      await start(tester);
      await choose(tester);
      backend.loseAnswer = (request) => request.method == 'POST';
      await book(tester);
      backend.loseAnswer = null;
      practice.appointments.single['status'] = 'cancelled';
      await tapText(tester, 'Try again');
      expect(find.text('Your appointment is booked'), findsNothing);
      expect(find.text('This appointment is cancelled'), findsOneWidget);
    });

    testWidgets('a taken slot leads back to new times', (tester) async {
      await start(tester);
      await choose(tester);
      addAppointment(email: 'other@example.com');
      await book(tester);
      expect(find.textContaining('That slot was just taken'), findsOneWidget);
      expect(find.text('Choose a time'), findsOneWidget);
      expect(find.text('9:00 AM'), findsNothing);
      await tapText(tester, '10:00 AM');
      await back(tester);
      expect(find.textContaining('just taken'), findsNothing);
    });

    testWidgets('a new price and length are shown before booking', (
      tester,
    ) async {
      await start(tester);
      await choose(tester);
      practice.services.single
        ..['priceCents'] = 990000
        ..['durationMin'] = 45;
      await book(tester);
      expect(
        find.textContaining('It is now 45 min for PKR 9,900.'),
        findsOneWidget,
      );
      expect(find.text('PKR 9,900'), findsOneWidget);
      expect(find.text('45 min'), findsOneWidget);
      expect(practice.appointments, isEmpty);
      await book(tester);
      expect(practice.appointments.single['priceCents'], 990000);
      expect(practice.appointments.single['durationMin'], 45);
    });

    testWidgets('a new price that cannot be loaded is never booked', (
      tester,
    ) async {
      await start(tester);
      await choose(tester);
      practice.services.single['priceCents'] = 990000;
      backend.intercept = (request) => request.method == 'GET'
          ? FakeBackend.error(500, 'INTERNAL_ERROR')
          : null;
      await book(tester);
      expect(find.textContaining('could not load'), findsOneWidget);
      expect(find.textContaining('may be booked'), findsNothing);
      backend.intercept = null;
      await tapText(tester, 'Try again');
      expect(find.textContaining('now 30 min for PKR 9,900'), findsOneWidget);
      expect(practice.appointments, isEmpty);
    });

    testWidgets('ten appointments are the most', (tester) async {
      for (var i = 0; i < 10; i++) {
        addAppointment(date: day.addDays(i + 1));
      }
      await start(tester);
      await choose(tester);
      await book(tester);
      expect(find.text(appointmentLimitMessage), findsOneWidget);
      await tapText(tester, 'My appointments');
      expect(find.text('Upcoming'), findsOneWidget);
    });

    for (final code in [
      ApiErrorCode.practiceNotFound,
      ApiErrorCode.serviceNotFound,
      ApiErrorCode.staffNotFound,
    ]) {
      testWidgets('${code.wireName} leads back to the practice', (
        tester,
      ) async {
        await start(tester);
        await choose(tester);
        backend.intercept = (request) => request.method == 'POST'
            ? FakeBackend.error(404, code.wireName!)
            : null;
        await book(tester);
        expect(find.text(codeMessage(code)), findsOneWidget);
        expect(find.text('Nothing was booked.'), findsOneWidget);
        expect(find.text('Book appointment'), findsNothing);
        await tapText(tester, 'Back to the practice');
        expect(find.text('Choose a service'), findsOneWidget);
      });
    }

    testWidgets('CUSTOMERS_ONLY is explained, without a dead button', (
      tester,
    ) async {
      await start(tester);
      await choose(tester);
      backend.intercept = (request) => request.method == 'POST'
          ? FakeBackend.error(403, 'CUSTOMERS_ONLY')
          : null;
      await book(tester);
      expect(find.textContaining('Only customers can'), findsOneWidget);
      expect(find.text('Book appointment'), findsNothing);
    });

    testWidgets('too many tries: the button waits', (tester) async {
      await start(tester);
      await choose(tester);
      backend.intercept = (request) => request.method == 'POST'
          ? FakeBackend.error(429, 'RATE_LIMITED', retryAfter: '30')
          : null;
      await tester.ensureVisible(find.text('Book appointment'));
      await tester.tap(find.text('Book appointment'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.textContaining('wait 30 seconds'), findsOneWidget);
      await tester.tap(find.textContaining('Wait 0:'), warnIfMissed: false);
      await tester.pump();
      expect(sent('POST'), hasLength(1));
    });

    testWidgets('an owner previews everything but cannot book', (tester) async {
      backend.addUser(email: owner, role: 'owner');
      await start(tester, email: owner);
      await tapOn(
        tester,
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('Practice'),
        ),
      );
      await tapText(tester, 'Preview');
      await tapText(tester, 'Cleaning');
      await tapText(tester, 'Dr. Sara');
      await tapOn(tester, on(day));
      await tapText(tester, '9:00 AM');
      expect(find.text('Only customers can book'), findsOneWidget);
      expect(find.text('PKR 2,500'), findsOneWidget);
      expect(find.text('Book appointment'), findsNothing);
      expect(sent('GET'), isEmpty);
      expect(sent('POST'), isEmpty);
    });

    testWidgets('all times are the practice\'s, not the device\'s', (
      tester,
    ) async {
      practice
        ..details!['timezone'] = 'Pacific/Auckland'
        ..slots.clear()
        ..addSlots(day, ['00:15'], staffIds: [ids.sara], offset: '+13:00')
        ..addSlots(day, ['23:45'], staffIds: [ids.sara], offset: '+13:00');
      await start(tester);
      await choose(tester, time: '12:15 AM');
      expect(find.text('12:15 AM, Auckland time'), findsOneWidget);
      await book(tester);
      // In UTC and in most of the world it is still the day before.
      expect(practice.appointments.single['startsAt'], '2027-01-06T11:15:00Z');
      expect(find.text('Thu 7 Jan 2027'), findsOneWidget);
      expect(find.textContaining('Wed 6 Jan 2027, 12:15 AM'), findsOneWidget);
      await tapText(tester, 'My appointments');
      await tapText(tester, 'Thu 7 Jan 2027, 12:15 AM');
      await tapText(tester, 'Reschedule');
      expect(find.textContaining('shown in Auckland time'), findsOneWidget);
      await tapOn(tester, on(day));
      await tapText(tester, '11:45 PM');
      expect(
        find.textContaining('Thu 7 Jan 2027, 11:45 PM, Auckland time'),
        findsOneWidget,
      );
    });
  });

  group('my appointments', () {
    testWidgets('empty leads to finding a dentist', (tester) async {
      await start(tester);
      await tapText(tester, 'My appointments');
      expect(find.text('No appointments yet'), findsOneWidget);
      await tapOn(tester, find.widgetWithText(FilledButton, 'Find a dentist'));
      expect(find.text('Name or address'), findsOneWidget);
    });

    testWidgets('upcoming and past, with their status', (tester) async {
      addAppointment(time: '10:00');
      addAppointment();
      addAppointment(date: day.addDays(1), status: 'cancelled');
      addAppointment(date: today.addDays(-3), status: 'completed');
      addAppointment(date: today.addDays(-4), status: 'no_show');
      addAppointment(date: today.addDays(-5));
      addAppointment(time: '11:00', email: 'other@example.com');
      await start(tester);
      await tapText(tester, 'My appointments');
      final titles = [
        for (final tile in tester.widgetList<ListTile>(find.byType(ListTile)))
          (tile.title! as Text).data,
      ];
      expect(titles, [
        'Thu 7 Jan 2027, 9:00 AM',
        'Thu 7 Jan 2027, 10:00 AM',
        'Fri 8 Jan 2027, 9:00 AM',
        'Fri 1 Jan 2027, 9:00 AM',
        'Thu 31 Dec 2026, 9:00 AM',
        'Wed 30 Dec 2026, 9:00 AM',
      ]);
      for (final (status, count) in [
        ('Booked', 2),
        ('Cancelled', 1),
        ('Completed', 1),
        ('Missed', 1),
        ('Over', 1),
      ]) {
        expect(
          find.textContaining(RegExp('\n$status\$')),
          findsNWidgets(count),
          reason: status,
        );
      }
      expect(find.textContaining('Only the last'), findsNothing);
    });

    testWidgets('says when older ones are left out', (tester) async {
      for (var i = 1; i <= 51; i++) {
        addAppointment(date: today.addDays(-i), status: 'completed');
      }
      await start(tester);
      await tapText(tester, 'My appointments');
      expect(find.text('No upcoming appointments'), findsOneWidget);
      expect(find.text('Only the last 50 are shown.'), findsOneWidget);
    });

    testWidgets('errors, pull down and coming back to the app', (tester) async {
      await start(tester);
      backend.offline = true;
      await tapText(tester, 'My appointments');
      expect(find.textContaining('could not reach'), findsOneWidget);
      backend.offline = false;
      await tapText(tester, 'Try again');
      expect(find.text('No appointments yet'), findsOneWidget);

      addAppointment();
      await tester.flingFrom(const Offset(195, 600), const Offset(0, 240), 999);
      await tester.pumpAndSettle();
      expect(find.text('Thu 7 Jan 2027, 9:00 AM'), findsOneWidget);

      practice.appointments.single['startTime'] = '10:00';
      await resume(tester);
      expect(find.text('Thu 7 Jan 2027, 10:00 AM'), findsOneWidget);

      backend.offline = true;
      await resume(tester);
      expect(find.textContaining('What you see may be old'), findsOneWidget);
      expect(find.text('Thu 7 Jan 2027, 10:00 AM'), findsOneWidget);
    });

    testWidgets('nothing is asked after leaving', (tester) async {
      addAppointment();
      await openAppointment(tester);
      await back(tester);
      final hold = backend.hold = Completer<void>();
      await tester.tap(find.text('Thu 7 Jan 2027, 9:00 AM'));
      await tester.pump(const Duration(seconds: 1));
      await tester.binding.handlePopRoute();
      await tester.pump(const Duration(seconds: 1));
      await tester.binding.handlePopRoute();
      await tester.pump(const Duration(seconds: 1));
      hold.complete();
      backend.hold = null;
      await tester.pumpAndSettle();
      final requests = backend.requests.length;
      await tester.pump(const Duration(minutes: 5));
      await resume(tester);
      expect(backend.requests, hasLength(requests));
    });
  });

  group('one appointment', () {
    Future<void> confirmCancel(WidgetTester tester) async {
      await tapText(tester, 'Cancel appointment');
      await tapOn(tester, find.text('Cancel appointment').last);
    }

    testWidgets('cancelling asks first and frees the time', (tester) async {
      final appointment = addAppointment();
      await openAppointment(tester);
      await tapText(tester, 'Cancel appointment');
      expect(find.text('Cancel this appointment?'), findsOneWidget);
      await tapText(tester, 'Keep it');
      expect(sent('POST'), isEmpty);

      await tapText(tester, 'Cancel appointment');
      final hold = backend.hold = Completer<void>();
      final yes = find.text('Cancel appointment').last;
      await tester.tap(yes);
      await tester.tap(yes, warnIfMissed: false);
      await tester.pump();
      await tester.tap(find.text('Cancelling...'), warnIfMissed: false);
      hold.complete();
      backend.hold = null;
      await tester.pumpAndSettle();
      expect(sent('POST', 'cancel'), hasLength(1));
      expect(appointment['status'], 'cancelled');
      expect(find.text('This appointment is cancelled'), findsOneWidget);
      expect(find.text('Reschedule'), findsNothing);
      expect(find.text('Cancel appointment'), findsNothing);
      await back(tester);
      expect(find.text('Past and cancelled'), findsOneWidget);
    });

    testWidgets('a lost answer to cancel shows the truth', (tester) async {
      addAppointment();
      await openAppointment(tester);
      backend.loseAnswer = (request) => request.method == 'POST';
      await confirmCancel(tester);
      expect(find.text('This appointment is cancelled'), findsOneWidget);
      expect(find.text('Cancel this appointment?'), findsNothing);
    });

    testWidgets('a cancel that did not arrive says so', (tester) async {
      final appointment = addAppointment();
      await openAppointment(tester);
      backend.intercept = (request) => request.method == 'POST'
          ? FakeBackend.error(503, 'DATABASE_UNAVAILABLE')
          : null;
      await confirmCancel(tester);
      expect(find.textContaining('was not cancelled when we'), findsOneWidget);
      backend.intercept = null;
      await tapText(tester, 'Try again');
      expect(appointment['status'], 'cancelled');
      expect(find.text('This appointment is cancelled'), findsOneWidget);
    });

    testWidgets('a cancel that nobody can check is not shown as booked', (
      tester,
    ) async {
      addAppointment();
      await openAppointment(tester);
      backend.loseAnswer = (request) {
        if (request.method == 'POST') backend.offline = true;
        return backend.offline;
      };
      await confirmCancel(tester);
      expect(find.textContaining('may be cancelled'), findsOneWidget);
      await tapText(tester, 'Close');
      expect(find.text('Booked'), findsNothing);
      backend
        ..offline = false
        ..loseAnswer = null;
      await tapText(tester, 'Try again');
      expect(find.text('This appointment is cancelled'), findsOneWidget);
    });

    testWidgets('too late says why and names the practice', (tester) async {
      addAppointment(date: today);
      await openAppointment(tester, '${today.label}, 9:00 AM');
      expect(find.text('It cannot be changed in the app'), findsOneWidget);
      expect(
        find.textContaining('contact the practice: Bright Dental, 1 Main Road'),
        findsOneWidget,
      );
      expect(find.text('Reschedule'), findsNothing);
      expect(find.text('Cancel appointment'), findsNothing);
    });

    for (final (status, title) in [
      ('completed', 'This appointment is over'),
      ('no_show', 'This appointment was missed'),
      ('booked', 'It cannot be changed any more'),
    ]) {
      testWidgets('a past one that is $status has no buttons', (tester) async {
        addAppointment(date: today.addDays(-2), status: status);
        await openAppointment(tester, 'Sat 2 Jan 2027, 9:00 AM');
        expect(find.text(title), findsOneWidget);
        expect(find.textContaining('1 Main Road'), findsNWidgets(2));
        expect(find.text('Reschedule'), findsNothing);
      });
    }

    testWidgets('became too late while the page was open', (tester) async {
      addAppointment();
      await openAppointment(tester);
      practice.now = DateTime.utc(2027, 1, 6, 5);
      await confirmCancel(tester);
      expect(find.text(codeMessage(ApiErrorCode.tooLate)), findsOneWidget);
      expect(find.text('Cancel appointment'), findsNothing);
      await tapText(tester, 'Close');
      expect(find.text('It cannot be changed in the app'), findsOneWidget);
    });

    testWidgets('closed by the practice while the page was open', (
      tester,
    ) async {
      final appointment = addAppointment();
      await openAppointment(tester);
      appointment['status'] = 'completed';
      await confirmCancel(tester);
      expect(
        find.text(codeMessage(ApiErrorCode.appointmentClosed)),
        findsOneWidget,
      );
      await tapText(tester, 'Close');
      expect(find.text('This appointment is over'), findsOneWidget);
    });

    testWidgets('one that is gone leads back', (tester) async {
      addAppointment();
      await start(tester);
      await tapText(tester, 'My appointments');
      practice.appointments.clear();
      await tapText(tester, 'Thu 7 Jan 2027, 9:00 AM');
      expect(find.text('This appointment is not there'), findsOneWidget);
      await tapOn(tester, find.widgetWithText(FilledButton, 'Back'));
      expect(find.text('No appointments yet'), findsOneWidget);
    });
  });

  group('rescheduling', () {
    Future<void> openMove(WidgetTester tester) async {
      await openAppointment(tester);
      await tapText(tester, 'Reschedule');
      await tapOn(tester, on(day));
    }

    Future<void> move(WidgetTester tester) =>
        tapText(tester, 'Move appointment');

    testWidgets('starts with the same person and shows old and new', (
      tester,
    ) async {
      final appointment = addAppointment();
      await openMove(tester);
      expect(
        sent('GET', 'slots').first.url.queryParameters['staffId'],
        ids.sara,
      );
      expect(find.textContaining('Your time now: Thu 7 Jan'), findsOneWidget);
      expect(find.text('2:00 PM'), findsNothing);
      await tapText(tester, '10:00 AM');
      expect(
        find.text('Thu 7 Jan 2027, 9:00 AM, Karachi time\nWith Dr. Sara'),
        findsOneWidget,
      );
      expect(
        find.text('Thu 7 Jan 2027, 10:00 AM, Karachi time\nWith Dr. Sara'),
        findsOneWidget,
      );
      final hold = backend.hold = Completer<void>();
      final button = find.text('Move appointment');
      await tester.tap(button);
      await tester.tap(button, warnIfMissed: false);
      await tester.pump();
      hold.complete();
      backend.hold = null;
      await tester.pumpAndSettle();
      expect(sent('PUT'), hasLength(1));
      expect(appointment['startTime'], '10:00');
      expect(find.text('Your appointment was moved.'), findsOneWidget);
      expect(find.text('10:00 AM, Karachi time'), findsOneWidget);
      await back(tester);
      expect(find.text('Thu 7 Jan 2027, 10:00 AM'), findsOneWidget);
    });

    testWidgets('can switch to anyone and back', (tester) async {
      final appointment = addAppointment();
      await openMove(tester);
      await tapText(tester, 'Show times with anyone');
      await tapOn(tester, on(day));
      expect(
        sent('GET', 'slots').last.url.queryParameters,
        isNot(contains('staffId')),
      );
      expect(find.text('10:00 AM'), findsOneWidget);
      await tapText(tester, '2:00 PM');
      expect(find.textContaining('Dr. Sara is not free then'), findsOneWidget);
      await back(tester);
      await tapText(tester, 'Show only times with Dr. Sara');
      await tapOn(tester, on(day));
      expect(find.text('2:00 PM'), findsNothing);
      await tapText(tester, 'Show times with anyone');
      await tapOn(tester, on(day));
      await tapText(tester, '2:00 PM');
      await move(tester);
      expect(jsonDecode(sent('PUT').single.body), {
        'staffId': null,
        'startsAt': '2027-01-07T09:00:00Z',
      });
      expect((appointment['staff']! as Json)['name'], 'Dr. Ali');
      expect(find.text('Dr. Ali'), findsOneWidget);
    });

    testWidgets('the time it already has is not sent', (tester) async {
      addAppointment();
      await openMove(tester);
      await tapText(tester, '9:00 AM');
      expect(find.text('This is your time now'), findsOneWidget);
      await tapText(tester, 'Choose another time');
      expect(find.text('Choose a time'), findsOneWidget);
      expect(sent('PUT'), isEmpty);
    });

    testWidgets('warns when the new time cannot be changed', (tester) async {
      addAppointment();
      await openMove(tester);
      await tapOn(tester, on(today));
      await tapText(tester, '9:00 AM');
      expect(find.text('You will not be able to change this'), findsOneWidget);
    });

    testWidgets('a taken slot leads back to new times', (tester) async {
      final appointment = addAppointment();
      await openMove(tester);
      await tapText(tester, '10:00 AM');
      addAppointment(time: '10:00', email: 'other@example.com');
      await move(tester);
      expect(find.textContaining('That slot was just taken'), findsOneWidget);
      expect(find.text('10:00 AM'), findsNothing);
      expect(find.text('11:00 AM'), findsOneWidget);
      expect(appointment['startTime'], '09:00');
    });

    testWidgets('a lost answer shows the truth', (tester) async {
      addAppointment();
      await openMove(tester);
      await tapText(tester, '10:00 AM');
      backend.loseAnswer = (request) => request.method == 'PUT';
      await move(tester);
      expect(find.text('Your appointment was moved.'), findsOneWidget);
      expect(find.text('10:00 AM, Karachi time'), findsOneWidget);
    });

    testWidgets('a move that did not arrive can be sent again', (tester) async {
      final appointment = addAppointment();
      await openMove(tester);
      await tapText(tester, '10:00 AM');
      backend.intercept = (request) => request.method == 'PUT'
          ? FakeBackend.error(500, 'INTERNAL_ERROR')
          : null;
      await move(tester);
      expect(find.textContaining('was not moved when we'), findsOneWidget);
      backend.intercept = null;
      await tapText(tester, 'Try again');
      expect(appointment['startTime'], '10:00');
      expect(find.text('Your appointment was moved.'), findsOneWidget);
    });

    testWidgets('a move that nobody can check may have worked', (tester) async {
      addAppointment();
      await openMove(tester);
      await tapText(tester, '10:00 AM');
      backend.loseAnswer = (request) {
        if (request.method == 'PUT') backend.offline = true;
        return backend.offline;
      };
      await move(tester);
      expect(find.textContaining('may be moved'), findsOneWidget);
      await tapText(tester, 'Back to the appointment');
      expect(find.text('9:00 AM, Karachi time'), findsNothing);
      backend
        ..offline = false
        ..loseAnswer = null;
      await tapText(tester, 'Try again');
      expect(find.text('10:00 AM, Karachi time'), findsOneWidget);
    });

    testWidgets('became too late: no more times, and the page says why', (
      tester,
    ) async {
      addAppointment();
      await openAppointment(tester);
      practice.now = DateTime.utc(2027, 1, 6, 5);
      await tapText(tester, 'Reschedule');
      expect(find.text('It cannot be moved'), findsOneWidget);
      expect(find.text(codeMessage(ApiErrorCode.tooLate)), findsOneWidget);
      expect(find.text('Try again'), findsNothing);
      await tapText(tester, 'Back to the appointment');
      expect(find.text('It cannot be changed in the app'), findsOneWidget);
    });

    testWidgets('closed while confirming', (tester) async {
      final appointment = addAppointment();
      await openMove(tester);
      await tapText(tester, '10:00 AM');
      appointment['status'] = 'cancelled';
      await move(tester);
      expect(
        find.text(codeMessage(ApiErrorCode.appointmentClosed)),
        findsOneWidget,
      );
      expect(find.text('Move appointment'), findsNothing);
      await tapText(tester, 'Back to the appointment');
      expect(find.text('This appointment is cancelled'), findsOneWidget);
    });

    testWidgets('someone who left can be replaced', (tester) async {
      addAppointment();
      await openAppointment(tester);
      practice.hours.remove(ids.sara);
      await tapText(tester, 'Reschedule');
      expect(find.text('Dr. Sara is not available any more'), findsOneWidget);
      await tapText(tester, 'Show times with anyone');
      await tapOn(tester, on(day));
      expect(find.text('2:00 PM'), findsOneWidget);
    });

    testWidgets('someone who left while confirming', (tester) async {
      addAppointment();
      await openMove(tester);
      await tapText(tester, '10:00 AM');
      backend.intercept = (request) => request.method == 'PUT'
          ? FakeBackend.error(404, 'STAFF_NOT_FOUND')
          : null;
      practice.hours.remove(ids.sara);
      await move(tester);
      expect(find.textContaining('The old time is still'), findsOneWidget);
      await tapText(tester, 'Choose another time');
      expect(find.text('Dr. Sara is not available any more'), findsOneWidget);
    });

    testWidgets('a service that is gone keeps the appointment', (tester) async {
      addAppointment();
      await openAppointment(tester);
      practice.hours.clear();
      await tapText(tester, 'Reschedule');
      await tapText(tester, 'Show times with anyone');
      expect(find.text(serviceGoneMessage), findsOneWidget);
      await tapText(tester, 'Back to the appointment');
      expect(find.text('Reschedule'), findsOneWidget);
    });
  });

  group('the owner', () {
    Future<void> openStaff(WidgetTester tester) async {
      backend.addUser(email: owner, role: 'owner');
      await start(tester, email: owner);
      await tapOn(
        tester,
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('Staff'),
        ),
      );
      await tapText(tester, 'Dr. Sara');
    }

    testWidgets('cannot remove staff with appointments', (tester) async {
      final appointment = addAppointment();
      await openStaff(tester);
      await tapText(tester, 'Remove staff member');
      await tapText(tester, 'Remove');
      expect(find.text(staffHasAppointments('Dr. Sara')), findsOneWidget);
      expect(find.text('Remove'), findsNothing);
      await tapText(tester, 'Close');
      expect(practice.staff, hasLength(2));

      appointment['status'] = 'cancelled';
      await tapText(tester, 'Remove staff member');
      await tapText(tester, 'Remove');
      expect(practice.staff, hasLength(1));
    });

    testWidgets('cannot remove a service with appointments', (tester) async {
      addAppointment();
      backend.addUser(email: owner, role: 'owner');
      await start(tester, email: owner);
      await tapText(tester, 'Services');
      await tapOn(tester, find.byTooltip('Remove Cleaning'));
      await tapText(tester, 'Remove');
      expect(find.text(serviceHasAppointments('Cleaning')), findsOneWidget);
      expect(practice.services, hasLength(1));
    });

    Future<void> addDaysOff(WidgetTester tester) async {
      await openStaff(tester);
      await tapText(tester, 'Add days off');
      await tapText(tester, 'First day off');
      await tapText(tester, 'OK');
      await tapOn(tester, find.widgetWithText(FilledButton, 'Save'));
    }

    final deviceToday = PlainDate.fromDateTime(DateTime.now());

    for (final (count, title) in [
      (1, '1 appointment stays booked'),
      (2, '2 appointments stay booked'),
    ]) {
      testWidgets('hears that $count stay booked on days off', (tester) async {
        practice.now = DateTime.utc(2020);
        for (var i = 0; i < count; i++) {
          addAppointment(date: deviceToday, time: '1$i:00');
        }
        await addDaysOff(tester);
        expect(find.text(title), findsOneWidget);
        expect(find.textContaining('are not cancelled'), findsOneWidget);
        await tapText(tester, 'OK');
        expect(find.text(deviceToday.label), findsOneWidget);
      });
    }

    testWidgets('hears nothing when no appointment is touched', (tester) async {
      addAppointment(date: deviceToday.addDays(400));
      await addDaysOff(tester);
      expect(find.textContaining('stay'), findsNothing);
      expect(find.text(deviceToday.label), findsOneWidget);
    });

    testWidgets('is told to check when the count got lost', (tester) async {
      backend.loseAnswer = (request) => request.method == 'POST';
      await addDaysOff(tester);
      expect(find.text('Check for booked appointments'), findsOneWidget);
    });
  });

  // Any overflow fails the test by itself.
  for (final (size, scale) in const [
    (Size(320, 568), 1.0),
    (Size(320, 568), 2.0),
    (Size(1280, 800), 1.0),
  ]) {
    testWidgets('every booking page fits and is labelled at '
        '${size.width.toInt()} wide, text x$scale', (tester) async {
      final semantics = tester.ensureSemantics();
      Future<void> check() async {
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
      }

      addAppointment(date: today, time: '16:00');
      await start(tester, size: size, textScale: scale);
      await openTimes(tester);
      await tapOn(tester, on(today));
      await tapText(tester, '9:00 AM');
      expect(
        tester.getSemantics(find.text('You will not be able to change this')),
        isSemantics(isLiveRegion: true),
      );
      await check(); // With the warning.
      await back(tester);
      await tapOn(tester, on(day));
      await tapText(tester, '9:00 AM');
      backend.loseAnswer = (request) => request.method == 'POST';
      await book(tester);
      await check();
      backend.loseAnswer = null;
      await tapText(tester, 'Try again');
      expect(
        tester.getSemantics(find.text('Your appointment is booked')),
        isSemantics(isLiveRegion: true),
      );
      await check();
      await tapOn(tester, find.widgetWithText(FilledButton, 'My appointments'));
      await check();
      await tapText(tester, '${today.label}, 4:00 PM');
      await check(); // Too late to change.
      await back(tester);
      await tapText(tester, '${day.label}, 9:00 AM');
      await check();
      await tapText(tester, 'Reschedule');
      await check();
      await tapOn(tester, on(day));
      await tapText(tester, '10:00 AM');
      await check();
      addAppointment(time: '10:00', email: 'other@example.com');
      await tapText(tester, 'Move appointment');
      await check(); // Just taken.
      await back(tester);
      await tapText(tester, 'Cancel appointment');
      await check();
      semantics.dispose();
    });
  }
}
