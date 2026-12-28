import 'dart:async';

import 'package:bookeasy/app.dart';
import 'package:bookeasy/auth/auth_controller.dart';
import 'package:bookeasy/screens/owner/owner_shell.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_backend.dart';
import 'support/fake_business.dart';

const email = 'sara@example.com';

void main() {
  late FakeBackend backend;
  late FakeBusiness practice;
  late FakeTokenStore store;

  setUp(() {
    backend = FakeBackend()..addUser(role: 'owner');
    practice = backend.businessOf(email);
    store = FakeTokenStore(FakeBackend.tokenFor(email));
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
    await tester.pumpWidget(
      BookEasyApp(auth: controllerFor(backend, store), client: backend.client),
    );
    await tester.pumpAndSettle();
  }

  Finder field(String label) => find.widgetWithText(TextFormField, label);

  Future<void> tapOn(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> tapText(WidgetTester tester, String text) =>
      tapOn(tester, find.text(text));

  Future<void> save(WidgetTester tester) =>
      tapOn(tester, find.widgetWithText(FilledButton, 'Save'));

  /// The section button, not a page heading with the same word.
  Future<void> openSection(WidgetTester tester, String label) => tapOn(
    tester,
    find.descendant(of: find.byType(NavigationBar), matching: find.text(label)),
  );

  Future<void> back(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
  }

  Future<void> fillPractice(WidgetTester tester) async {
    await tester.enterText(field('Practice name'), ' Bright Dental ');
    await tester.enterText(field('Address'), '1 Main Road');
    await tapText(tester, 'Time zone');
    await tester.enterText(find.byType(TextField).last, 'kolkata');
    await tester.pumpAndSettle();
    await tapText(tester, 'Asia/Kolkata');
    await tapText(tester, 'Currency');
    await tapOn(tester, find.text('PKR - Pakistani rupee').last);
  }

  testWidgets('from first login to a bookable staff member', (tester) async {
    await start(tester);
    expect(find.text('Set up your practice'), findsOneWidget);
    expect(find.text('Log out'), findsOneWidget);

    await save(tester);
    expect(find.text('Enter a name'), findsOneWidget);
    expect(find.text('Enter the address'), findsOneWidget);
    expect(find.text('Choose the time zone'), findsOneWidget);
    expect(find.text('Choose the currency'), findsOneWidget);

    await fillPractice(tester);
    await save(tester);
    expect(practice.details, containsPair('name', 'Bright Dental'));
    expect(practice.details, containsPair('timezone', 'Asia/Calcutta'));
    expect(practice.details, containsPair('currency', 'PKR'));

    await tapText(tester, 'Add your first service');
    await tester.enterText(field('Name'), 'Cleaning');
    await tester.enterText(field('Length in minutes'), '45');
    await tester.enterText(field('Price in PKR'), '2,500');
    await save(tester);
    expect(find.text('45 min - PKR 2,500'), findsOneWidget);
    expect(practice.services.single['priceCents'], 250000);

    await tapText(tester, 'Go to staff');
    await tapText(tester, 'Add your first staff member');
    await tester.enterText(field('Name'), 'Dr. Sara');
    await tapText(tester, 'Cleaning');
    await save(tester);
    expect(practice.staff.single['serviceIds'], [
      practice.services.single['id'],
    ]);

    // The new staff member's page opens and asks for hours.
    await tapText(tester, 'Set hours');
    await tapOn(tester, find.text('Add hours').first);
    await tapText(tester, 'Copy to other days');
    await tapText(tester, 'All other days');
    await tapText(tester, 'Copy');
    await save(tester);
    expect(practice.hours.values.single, hasLength(7));
    expect(find.text('9:00 AM to 5:00 PM'), findsNWidgets(7));
    expect(find.text('Times are local to Asia/Kolkata.'), findsOneWidget);
  });

  testWidgets('services can be edited and removed', (tester) async {
    practice
      ..setUp(currency: 'USD')
      ..addService('Cleaning', cents: 4999);
    await start(tester);
    await tapText(tester, 'Cleaning');
    expect(find.text('49.99'), findsOneWidget);
    await tester.enterText(field('Price in USD'), '60');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('30 min - USD 60'), findsOneWidget);

    await tapOn(tester, find.byTooltip('Remove Cleaning'));
    await tapText(tester, 'Cancel');
    expect(practice.services, hasLength(1));

    await tapOn(tester, find.byTooltip('Remove Cleaning'));
    await tapText(tester, 'Remove');
    expect(practice.services, isEmpty);
    expect(find.text('Start with your services'), findsOneWidget);
  });

  testWidgets('staff can be edited and removed', (tester) async {
    practice.setUp();
    final cleaning = practice.addService('Cleaning');
    final filling = practice.addService('Filling');
    practice.addStaff('Dr. Sara', serviceIds: [cleaning]);
    await start(tester);
    await openSection(tester, 'Staff');
    await tapText(tester, 'Dr. Sara');
    await tapText(tester, 'Edit name and services');
    await tapText(tester, 'Filling');
    await tapText(tester, 'Cleaning');
    await save(tester);
    expect(practice.staff.single['serviceIds'], [filling]);
    expect(find.text('Filling'), findsOneWidget);

    await tapText(tester, 'Remove staff member');
    await tapText(tester, 'Remove');
    expect(practice.staff, isEmpty);
    expect(find.text('Add the people who see patients'), findsOneWidget);
  });

  testWidgets('days off can be added and removed', (tester) async {
    practice.setUp();
    final id = practice.addStaff('Dr. Sara');
    await start(tester);
    await openSection(tester, 'Staff');
    await tapText(tester, 'Dr. Sara');
    await tapText(tester, 'Add days off');
    await save(tester);
    expect(find.text('Choose both dates'), findsOneWidget);

    await tapText(tester, 'First day off');
    await tapText(tester, 'OK');
    await save(tester);
    final today = DateTime.now();
    final expected =
        '${today.year}-${'${today.month}'.padLeft(2, '0')}-'
        '${'${today.day}'.padLeft(2, '0')}';
    final saved = practice.daysOff[id]!.single;
    expect(saved['startDate'], expected);
    expect(saved['endDate'], expected);

    await tapOn(tester, find.byIcon(Icons.delete_outline).first);
    await tapText(tester, 'Remove');
    expect(practice.daysOff[id], isEmpty);
    expect(find.text('No days off are planned.'), findsOneWidget);
  });

  testWidgets('the server decides whether days off are over', (tester) async {
    practice
      ..setUp()
      ..addStaff('Dr. Sara');
    await start(tester);
    await openSection(tester, 'Staff');
    await tapText(tester, 'Dr. Sara');
    await tapText(tester, 'Add days off');
    await tapText(tester, 'First day off');
    await tapText(tester, 'OK');
    backend.forced = FakeBackend.error(
      400,
      'INVALID_INPUT',
      message: 'These days are over',
    );
    await save(tester);
    expect(find.text('These days are over'), findsOneWidget);
  });

  testWidgets('overlapping hours cannot be saved', (tester) async {
    practice.setUp();
    final id = practice.addStaff('Dr. Sara');
    practice.hours[id] = [
      {'weekday': 1, 'startTime': '09:00', 'endTime': '13:00'},
      {'weekday': 1, 'startTime': '12:00', 'endTime': '17:00'},
    ];
    await start(tester);
    await openSection(tester, 'Staff');
    await tapText(tester, 'Dr. Sara');
    await tapText(tester, 'Edit hours');
    expect(find.text('These times overlap'), findsOneWidget);
    await save(tester);
    // The mistake itself says what is wrong, and gets the focus.
    expect(find.text('These times overlap'), findsOneWidget);
    expect(backend.log.where((line) => line.startsWith('PUT')), isEmpty);

    await tapOn(tester, find.byTooltip('Remove Monday 12:00 PM to 5:00 PM'));
    expect(find.text('These times overlap'), findsNothing);
    await save(tester);
    expect(practice.hours[id], hasLength(1));
  });

  testWidgets('a time can be changed with the time picker', (tester) async {
    practice.setUp();
    final id = practice.addStaff('Dr. Sara');
    practice.hours[id] = [
      {'weekday': 1, 'startTime': '09:00', 'endTime': '17:00'},
    ];
    await start(tester);
    await openSection(tester, 'Staff');
    await tapText(tester, 'Dr. Sara');
    await tapText(tester, 'Edit hours');
    await tapText(tester, '9:00 AM');
    await tapOn(tester, find.byIcon(Icons.keyboard_outlined));
    await tester.enterText(find.byType(TextField).first, '8');
    await tapText(tester, 'OK');
    expect(find.text('8:00 AM'), findsOneWidget);
    await save(tester);
    expect(practice.hours[id]!.single, containsPair('startTime', '08:00'));
  });

  testWidgets('changing the currency warns about prices', (tester) async {
    practice.setUp();
    await start(tester);
    await openSection(tester, 'Practice');
    await tapText(tester, 'Edit details');
    expect(find.textContaining('not converted'), findsNothing);
    await tapText(tester, 'PKR - Pakistani rupee');
    await tapOn(tester, find.text('USD - US dollar').last);
    expect(find.textContaining('PKR 2,500 becomes USD 2,500'), findsOneWidget);
    await save(tester);
    expect(find.text('USD - US dollar'), findsOneWidget);
  });

  testWidgets('a failed save keeps the form, and Save sends only once', (
    tester,
  ) async {
    practice.setUp();
    await start(tester);
    await tapText(tester, 'Add your first service');
    await tester.enterText(field('Name'), 'Cleaning');
    await tester.enterText(field('Price in PKR'), '10');

    backend.forced = FakeBackend.error(500, 'INTERNAL_ERROR');
    await save(tester);
    expect(find.textContaining('Save will check the list'), findsOneWidget);
    expect(find.text('Cleaning'), findsOneWidget);

    backend.forced = null;
    backend.requests.clear();
    final hold = backend.hold = Completer<void>();
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pump();
    expect(find.text('Saving...'), findsOneWidget);
    await tester.tap(find.byType(FilledButton), warnIfMissed: false);
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.text('Saving...'), findsOneWidget);
    hold.complete();
    await tester.pumpAndSettle();
    backend.forgetRechecks();
    // The list is checked before anything is sent a second time.
    expect(backend.log, ['GET /business/services', 'POST /business/services']);
    expect(practice.services, hasLength(1));
    expect(find.text('30 min - PKR 10'), findsOneWidget);
  });

  testWidgets('a lost answer does not lead to a duplicate', (tester) async {
    practice.setUp();
    await start(tester);
    await tapText(tester, 'Add your first service');
    await tester.enterText(field('Name'), 'Cleaning');
    await tester.enterText(field('Price in PKR'), '10');
    backend.loseAnswer = (request) => request.method == 'POST';
    await save(tester);
    expect(find.text('30 min - PKR 10'), findsOneWidget);
    expect(practice.services, hasLength(1));
  });

  testWidgets('leaving with unsaved changes asks first', (tester) async {
    practice
      ..setUp()
      ..addService('Cleaning');
    await start(tester);
    await tapText(tester, 'Cleaning');
    await back(tester);
    expect(find.text('Add service'), findsOneWidget, reason: 'unchanged');

    await tapText(tester, 'Cleaning');
    await tester.enterText(field('Name'), 'Polishing');
    await tester.pumpAndSettle();
    await back(tester);
    await tapText(tester, 'Keep editing');
    expect(find.text('Polishing'), findsOneWidget);
    await back(tester);
    await tapText(tester, 'Discard');
    expect(find.text('Cleaning'), findsOneWidget);
    expect(practice.services.single['name'], 'Cleaning');
  });

  testWidgets('log out during set up asks about typed details', (tester) async {
    await start(tester);
    await tester.enterText(field('Practice name'), 'Bright');
    await tester.pumpAndSettle();
    await tapText(tester, 'Log out');
    await tapText(tester, 'Keep editing');
    expect(find.text('Bright'), findsOneWidget);
    await tapText(tester, 'Log out');
    await tapText(tester, 'Discard');
    expect(find.text('Welcome back to BookEasy.'), findsOneWidget);
  });

  testWidgets('a load error offers Try again and Log out', (tester) async {
    practice.setUp();
    backend.intercept = (request) => request.url.path.endsWith('/business')
        ? FakeBackend.error(500, 'INTERNAL_ERROR')
        : null;
    await start(tester);
    expect(find.textContaining('went wrong'), findsOneWidget);
    expect(find.text('Log out'), findsOneWidget);
    backend.intercept = null;
    await tapText(tester, 'Try again');
    expect(find.text('Bright Dental'), findsOneWidget);
  });

  testWidgets('a removal error is shown in the dialog', (tester) async {
    practice
      ..setUp()
      ..addService('Cleaning');
    await start(tester);
    await tapOn(tester, find.byTooltip('Remove Cleaning'));
    backend.offline = true;
    await tapText(tester, 'Remove');
    expect(find.textContaining('could not reach'), findsOneWidget);
    backend.offline = false;
    await tapText(tester, 'Try again');
    expect(find.text('Cleaning'), findsNothing);
  });

  testWidgets('a 401 deep inside a form goes to log in with a reason', (
    tester,
  ) async {
    practice.setUp();
    await start(tester);
    await tapText(tester, 'Add your first service');
    await tester.enterText(field('Name'), 'Cleaning');
    await tester.enterText(field('Price in PKR'), '10');
    backend.forced = FakeBackend.error(401, 'SESSION_EXPIRED');
    await save(tester);
    expect(find.textContaining('login has expired'), findsOneWidget);
    expect(find.text('Welcome back to BookEasy.'), findsOneWidget);
    expect(find.text('Add service'), findsNothing);
    expect(store.token, isNull);
  });

  testWidgets('the next owner sees nothing from the last one', (tester) async {
    practice
      ..setUp()
      ..addService('Secret service');
    backend.addUser(name: 'Omar', email: 'omar@example.com', role: 'owner');
    backend.businessOf('omar@example.com').setUp(name: 'Omar Dental');
    await start(tester);
    expect(find.text('Secret service'), findsOneWidget);

    await tapText(tester, 'Log out');
    await tester.enterText(field('Email'), 'omar@example.com');
    await tester.enterText(field('Password'), 'password1');
    await tester.tap(find.widgetWithText(FilledButton, 'Log in'));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Secret service'), findsNothing);
      if (i > 0) expect(find.text('Bright Dental'), findsNothing);
    }
    expect(find.text('Omar Dental'), findsOneWidget);
    expect(
      backend.requests.last.headers['Authorization'],
      'Bearer ${FakeBackend.tokenFor('omar@example.com')}',
    );
  });

  testWidgets('works when the login could not be saved', (tester) async {
    practice.setUp();
    store = FakeTokenStore();
    await start(tester);
    store.broken = true;
    await tester.enterText(field('Email'), email);
    await tester.enterText(field('Password'), 'password1');
    await tapOn(tester, find.widgetWithText(FilledButton, 'Log in'));
    expect(find.text('Bright Dental'), findsOneWidget);
    expect(find.textContaining('could not save your login'), findsOneWidget);

    store.broken = false; // Lets the clean up finish.
    await tester.pump(AuthController.cleanUpInterval);
    await tester.pumpAndSettle();
  });

  Future<void> openStaffMember(WidgetTester tester) async {
    await openSection(tester, 'Staff');
    await tapText(tester, 'Dr. Sara');
  }

  testWidgets('a service removed here is dropped from staff', (tester) async {
    practice.setUp();
    final cleaning = practice.addService('Cleaning');
    final filling = practice.addService('Filling');
    practice.addStaff('Dr. Sara', serviceIds: [cleaning, filling]);
    await start(tester);
    await tapOn(tester, find.byTooltip('Remove Cleaning'));
    await tapText(tester, 'Remove');
    await openStaffMember(tester);
    await tapText(tester, 'Edit name and services');
    await tester.enterText(field('Name'), 'Dr. S');
    await save(tester);
    expect(practice.staff.single, containsPair('name', 'Dr. S'));
    expect(practice.staff.single['serviceIds'], [filling]);
  });

  testWidgets('a service removed on another device is explained', (
    tester,
  ) async {
    practice.setUp();
    final cleaning = practice.addService('Cleaning');
    practice.addStaff('Dr. Sara');
    await start(tester);
    await openStaffMember(tester);
    await tapText(tester, 'Edit name and services');
    await tapText(tester, 'Cleaning');
    practice.services.removeWhere((service) => service['id'] == cleaning);

    await save(tester);
    expect(find.text('A service does not exist'), findsOneWidget);
    expect(find.text('Cleaning'), findsNothing);
    await tester.enterText(field('Name'), 'Dr. S');
    await save(tester);
    expect(practice.staff.single, containsPair('name', 'Dr. S'));
    expect(practice.staff.single['serviceIds'], isEmpty);
  });

  testWidgets('an old service list never removes a service', (tester) async {
    practice
      ..setUp()
      ..addStaff('Dr. Sara');
    await start(tester);
    // Added on another device, while this one cannot reload its services.
    final added = practice.addService('Whitening');
    practice.staff.single['serviceIds'] = [added];
    backend.intercept = (request) => request.url.path.endsWith('/services')
        ? FakeBackend.error(500, 'INTERNAL_ERROR')
        : null;
    await openStaffMember(tester);
    await tapText(tester, 'Edit name and services');
    await tester.enterText(field('Name'), 'Dr. S');
    await save(tester);
    expect(find.textContaining('nothing was saved'), findsOneWidget);
    expect(practice.staff.single, containsPair('name', 'Dr. Sara'));

    backend.intercept = null;
    await save(tester);
    expect(practice.staff.single, containsPair('name', 'Dr. S'));
    expect(practice.staff.single['serviceIds'], [added]);
  });

  /// Opens a form, changes something, and returns.
  final changes = <String, Future<void> Function(WidgetTester tester)>{
    'practice': (tester) async {
      await openSection(tester, 'Practice');
      await tapText(tester, 'Edit details');
      await tester.enterText(field('Practice name'), 'New name');
    },
    'staff': (tester) async {
      await openStaffMember(tester);
      await tapText(tester, 'Edit name and services');
      await tester.enterText(field('Name'), 'New name');
    },
    'hours': (tester) async {
      await openStaffMember(tester);
      await tapText(tester, 'Set hours');
      await tapOn(tester, find.text('Add hours').first);
    },
    'days off': (tester) async {
      await openStaffMember(tester);
      await tapText(tester, 'Add days off');
      await tapText(tester, 'First day off');
      await tapText(tester, 'OK');
    },
  };

  for (final MapEntry(key: name, value: change) in changes.entries) {
    testWidgets('the $name form asks before losing changes', (tester) async {
      practice
        ..setUp()
        ..addStaff('Dr. Sara');
      await start(tester);
      await change(tester);
      await tester.pumpAndSettle();
      await back(tester);
      await tapText(tester, 'Keep editing');
      expect(find.widgetWithText(FilledButton, 'Save'), findsOneWidget);
      await back(tester);
      await tapText(tester, 'Discard');
      expect(find.widgetWithText(FilledButton, 'Save'), findsNothing);
      expect(
        backend.requests.where((request) => request.method != 'GET'),
        isEmpty,
      );
    });

    if (name == 'days off') continue;
    testWidgets('the $name form survives a save without an answer', (
      tester,
    ) async {
      practice
        ..setUp()
        ..addStaff('Dr. Sara');
      await start(tester);
      await change(tester);
      backend.loseAnswer = (request) => request.method == 'PUT';
      await save(tester);
      expect(find.textContaining('safe to try again'), findsOneWidget);
      expect(
        name == 'hours' ? find.text('9:00 AM') : find.text('New name'),
        findsOneWidget,
      );

      backend.loseAnswer = null;
      await save(tester);
      expect(find.widgetWithText(FilledButton, 'Save'), findsNothing);
      expect(
        backend.requests.where((request) => request.method == 'PUT'),
        hasLength(2),
      );
    });
  }

  testWidgets('a late 401 for the last owner leaves the next one alone', (
    tester,
  ) async {
    practice.setUp();
    backend.addUser(name: 'Omar', email: 'omar@example.com', role: 'owner');
    backend.businessOf('omar@example.com').setUp(name: 'Omar Dental');
    await start(tester);
    final sentBefore = backend.requests.length;
    final hold = backend.hold = Completer<void>();
    await openSection(tester, 'Practice'); // Loads the practice again.
    final heldRequests = backend.requests.length;
    backend.hold = null;

    await tapText(tester, 'Log out');
    await tester.enterText(field('Email'), 'omar@example.com');
    await tester.enterText(field('Password'), 'password1');
    await tapOn(tester, find.widgetWithText(FilledButton, 'Log in'));
    expect(find.text('Omar Dental'), findsOneWidget);

    var refused = 0;
    backend.intercept = (request) {
      if (request.headers['Authorization'] !=
          'Bearer ${FakeBackend.tokenFor(email)}') {
        return null;
      }
      refused++;
      return FakeBackend.error(401, 'SESSION_EXPIRED');
    };
    hold.complete();
    await tester.pumpAndSettle();
    expect(refused, heldRequests - sentBefore);
    expect(refused, greaterThan(0));
    expect(find.text('Omar Dental'), findsOneWidget);
    expect(store.token, FakeBackend.tokenFor('omar@example.com'));
  });

  testWidgets('the address keeps its line breaks', (tester) async {
    practice.setUp();
    await start(tester);
    await openSection(tester, 'Practice');
    await tapText(tester, 'Edit details');
    await tester.enterText(field('Address'), 'Floor 2\n1 Main Road\n');
    await save(tester);
    expect(practice.details!['address'], 'Floor 2\n1 Main Road');
    expect(find.text('Floor 2\n1 Main Road'), findsOneWidget);
  });

  testWidgets('set up: Back asks, and is blocked with Log out while saving', (
    tester,
  ) async {
    var exits = 0;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'SystemNavigator.pop') exits++;
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await start(tester);
    await fillPractice(tester);
    await back(tester);
    await tapText(tester, 'Keep editing');
    expect(exits, 0);

    final hold = backend.hold = Completer<void>();
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Save'));
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.tap(find.text('Log out'), warnIfMissed: false);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Saving...'), findsOneWidget);
    expect(find.text('Discard your changes?'), findsNothing);
    expect(exits, 0);

    backend.forced = FakeBackend.error(400, 'INVALID_INPUT', message: 'No');
    hold.complete();
    await tester.pumpAndSettle();
    await back(tester);
    await tapText(tester, 'Discard');
    expect(exits, 1);
    expect(find.text('Set up your practice'), findsOneWidget);
  });

  testWidgets('wide windows use a side rail', (tester) async {
    practice.setUp();
    await start(tester, size: const Size(1280, 800));
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
  });

  // Any overflow fails the test by itself.
  for (final (size, scale) in const [
    (Size(320, 568), 1.0),
    (Size(320, 568), 2.0),
    (Size(1280, 500), 2.0),
  ]) {
    testWidgets('every owner page fits and is labelled at '
        '${size.width.toInt()} wide, text x$scale', (tester) async {
      final semantics = tester.ensureSemantics();
      Future<void> check() async {
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
      }

      await start(tester, size: size, textScale: scale);
      await check();
      await tapText(tester, 'Time zone');
      await check();
      await back(tester);

      practice.setUp(name: 'The Very Long Name of a Dental Practice');
      final id = practice.addService('Deep cleaning and polishing');
      final staffId = practice.addStaff('Dr. Sara Khan', serviceIds: [id]);
      practice.hours[staffId] = [
        {'weekday': 1, 'startTime': '09:00', 'endTime': '12:00'},
        {'weekday': 1, 'startTime': '13:00', 'endTime': '17:30'},
      ];
      practice.daysOff[staffId] = [
        {'id': 'd', 'startDate': '2027-01-04', 'endDate': '2027-01-08'},
      ];
      await tester.pumpWidget(const SizedBox());
      await start(tester, size: size, textScale: scale);
      await check();
      await tapOn(tester, find.byIcon(OwnerSection.services.icon));
      await check();
      await tapOn(tester, find.text('Add service'));
      await check();
      await back(tester);
      await tapOn(tester, find.byTooltip('Remove Deep cleaning and polishing'));
      await check();
      await tapText(tester, 'Cancel');

      await tapOn(tester, find.byIcon(Icons.storefront_outlined));
      await check();
      await tapOn(tester, find.byIcon(Icons.people_outline));
      await check();
      await tapText(tester, 'Dr. Sara Khan');
      await check();
      await tapText(tester, 'Edit hours');
      await check();
      await tapText(tester, 'Copy to other days');
      await check();
      await tapText(tester, 'Cancel');
      await back(tester);
      await tapText(tester, 'Add days off');
      await check();
      semantics.dispose();
    });
  }

  testWidgets('the most services and staff is explained', (tester) async {
    practice.setUp();
    final services = [for (var i = 0; i < 100; i++) practice.addService('S$i')];
    for (var i = 0; i < 50; i++) {
      practice.addStaff('Dr. $i');
    }
    await start(tester);
    await tapText(tester, 'Add service');
    await tester.enterText(field('Name'), 'Cleaning');
    await tester.enterText(field('Price in PKR'), '10');
    await save(tester);
    expect(find.textContaining('already has 100 services'), findsOneWidget);
    expect(find.textContaining('frees a place'), findsOneWidget);
    expect(find.text('Cleaning'), findsOneWidget);
    expect(practice.services, hasLength(100));

    // A place was freed on another device, so the same form can be saved.
    practice.services.removeWhere((service) => service['id'] == services.first);
    await save(tester);
    expect(practice.services.last['name'], 'Cleaning');
    expect(practice.services, hasLength(100));

    await openSection(tester, 'Staff');
    await tapText(tester, 'Add staff');
    await tester.enterText(field('Name'), 'Dr. Sara');
    await tester.pumpAndSettle(); // Typing scrolls to the field first.
    await save(tester);
    expect(find.textContaining('already has 50 staff members'), findsOneWidget);
    expect(find.text('Dr. Sara'), findsOneWidget);
    expect(practice.staff, hasLength(50));
  });

  group('being found by customers', () {
    testWidgets('the code is shown large and can be copied', (tester) async {
      practice.setUp();
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await start(tester);
      await openSection(tester, 'Practice');
      expect(tester.getSize(find.text('ABC234')).height, greaterThan(40));
      expect(
        tester.widget<Text>(find.text('ABC234')).semanticsLabel,
        'A B C 2 3 4',
      );
      await tapText(tester, 'Copy');
      expect(copied, 'ABC234');
      expect(find.text('Code copied'), findsOneWidget);
    });

    testWidgets('each missing step is explained until the preview opens', (
      tester,
    ) async {
      practice.setUp();
      await start(tester);
      await openSection(tester, 'Practice');
      expect(
        find.text('Customers cannot find your practice yet'),
        findsOneWidget,
      );
      expect(find.text('Preview'), findsNothing);

      await tapText(tester, 'Go to services');
      await tapText(tester, 'Add your first service');
      await tester.enterText(field('Name'), 'Cleaning');
      await tester.enterText(field('Price in PKR'), '10');
      await save(tester);
      await openSection(tester, 'Practice');
      expect(find.textContaining('add a staff member'), findsOneWidget);

      practice.addStaff('Dr. Sara'); // On another device, with no services.
      await tapText(tester, 'Go to staff');
      await openSection(tester, 'Practice');
      expect(find.textContaining('None of your staff offers'), findsOneWidget);

      await tapText(tester, 'Go to staff');
      await tapText(tester, 'Dr. Sara');
      await tapText(tester, 'Edit name and services');
      await tapText(tester, 'Cleaning');
      await save(tester);
      await back(tester);
      await openSection(tester, 'Practice');

      await tapText(tester, 'Set hours for Dr. Sara');
      await tapText(tester, 'Set hours');
      await tapOn(tester, find.text('Add hours').first);
      await save(tester);
      await back(tester);
      // Right at once, without opening the section again.
      expect(find.text('Customers can find your practice'), findsOneWidget);

      await tapText(tester, 'Preview');
      expect(find.text('This is what customers see.'), findsOneWidget);
      expect(find.text('Bright Dental'), findsOneWidget);
      expect(find.text('30 min - PKR 10'), findsOneWidget);
    });

    testWidgets('a removed service is noticed at once', (tester) async {
      practice.setUpBookable();
      await start(tester);
      await openSection(tester, 'Services');
      await tapOn(tester, find.byTooltip('Remove Cleaning'));
      await tapOn(tester, find.text('Remove'));
      // Only the check after the removal has an answer.
      final hold = backend.hold = Completer<void>();
      await openSection(tester, 'Practice');
      expect(find.textContaining('First, add a service'), findsOneWidget);
      hold.complete();
      await tester.pumpAndSettle();
    });

    testWidgets('a failed check says so and can be repeated', (tester) async {
      practice.setUpBookable();
      await start(tester);
      await openSection(tester, 'Services');
      backend.intercept = (request) =>
          request.method == 'GET' && request.url.path == '/api/business'
          ? FakeBackend.error(500, 'INTERNAL_ERROR')
          : null;
      await tapOn(tester, find.byTooltip('Remove Cleaning'));
      await tapOn(tester, find.text('Remove'));
      await openSection(tester, 'Practice');
      expect(find.text('We could not check your practice'), findsOneWidget);
      expect(find.text('Preview'), findsNothing);
      backend.intercept = null;
      await tapText(tester, 'Try again');
      expect(
        find.text('Customers cannot find your practice yet'),
        findsOneWidget,
      );
    });

    testWidgets('a preview that is gone leads back and checks again', (
      tester,
    ) async {
      practice.setUpBookable();
      await start(tester);
      await openSection(tester, 'Practice');
      practice.hours.clear(); // On another device.
      await tapText(tester, 'Preview');
      expect(find.text('This practice is not available'), findsOneWidget);
      await tapText(tester, 'Back to your practice');
      expect(find.textContaining('has working hours'), findsOneWidget);
    });

    testWidgets('system Back from the preview checks again', (tester) async {
      practice.setUpBookable();
      await start(tester);
      await openSection(tester, 'Practice');
      await tapText(tester, 'Preview');
      practice.hours.clear(); // The open preview does not know this.
      await back(tester);
      expect(find.textContaining('has working hours'), findsOneWidget);

      practice.addHours(practice.staff.first['id']! as String);
      await openSection(tester, 'Practice');
      practice.hours.clear();
      await tapText(tester, 'Preview');
      expect(find.text('This practice is not available'), findsOneWidget);
      await back(tester);
      expect(find.textContaining('has working hours'), findsOneWidget);
    });

    testWidgets('an old status is not shown as a fact', (tester) async {
      practice.setUpBookable();
      await start(tester);
      backend.offline = true;
      await openSection(tester, 'Practice');
      expect(find.text('We could not check your practice'), findsOneWidget);
      expect(find.text('Customers can find your practice'), findsNothing);
      backend.offline = false;
      await tapText(tester, 'Try again');
      expect(find.text('Customers can find your practice'), findsOneWidget);
    });

    testWidgets('old lists do not name a missing step', (tester) async {
      practice.setUp();
      await start(tester);
      backend.intercept = (request) =>
          request.url.path == '/api/business/services'
          ? FakeBackend.error(500, 'INTERNAL_ERROR')
          : null;
      await openSection(tester, 'Practice');
      expect(find.textContaining('First, add a service'), findsNothing);
      expect(find.textContaining('You need a service'), findsOneWidget);
    });

    testWidgets('a running check is never called a failure', (tester) async {
      practice.setUpBookable();
      await start(tester);
      await openSection(tester, 'Services');
      final first = Completer<void>();
      backend.loseAnswer = (request) {
        if (request.method == 'DELETE') backend.hold = first;
        return false;
      };
      await tapOn(tester, find.byTooltip('Remove Cleaning'));
      await tapOn(tester, find.text('Remove'));
      final second = backend.hold = Completer<void>();
      await openSection(tester, 'Practice');
      expect(find.text('Checking your practice'), findsOneWidget);
      first.complete();
      await tester.pumpAndSettle();
      expect(find.text('Checking your practice'), findsOneWidget);
      second.complete();
      await tester.pumpAndSettle();
      expect(find.textContaining('First, add a service'), findsOneWidget);
    });

    testWidgets('saving the details also answers the check', (tester) async {
      practice.setUpBookable();
      await start(tester);
      backend.offline = true;
      await openSection(tester, 'Practice');
      backend.offline = false;
      await tapText(tester, 'Edit details');
      await tester.enterText(field('Practice name'), 'New Name');
      await save(tester);
      expect(find.text('Customers can find your practice'), findsOneWidget);
    });
  });

  testWidgets('customers never call the owner API', (tester) async {
    backend.addUser(role: 'customer');
    await start(tester);
    expect(find.text('Find a dentist'), findsOneWidget);
    expect(backend.log, ['GET /me', 'GET /practices']);
  });
}
