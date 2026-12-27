import 'package:bookeasy/api/api_error_code.dart';
import 'package:bookeasy/app.dart';
import 'package:bookeasy/error_messages.dart';
import 'package:bookeasy/widgets/broken_part.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import 'errors_test.dart' show documentedCodes;
import 'support/fake_backend.dart';
import 'support/fake_business.dart';

const email = 'sara@example.com';

void main() {
  late FakeBackend backend;
  late FakeBusiness practice;
  late FakeTokenStore store;

  setUp(() {
    backend = FakeBackend();
    practice = backend.businessOf(email);
    store = FakeTokenStore();
  });

  Future<void> start(
    WidgetTester tester, {
    Size size = const Size(390, 844),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      BookEasyApp(auth: controllerFor(backend, store), client: backend.client),
    );
    await tester.pumpAndSettle();
  }

  Future<void> startAs(WidgetTester tester, String role) {
    backend.addUser(role: role);
    store.token = FakeBackend.tokenFor(email);
    return start(tester);
  }

  Finder field(String label) => find.widgetWithText(TextFormField, label);
  Finder button(String label) => find.widgetWithText(FilledButton, label);

  Future<void> tapOn(WidgetTester tester, Finder finder) async {
    await tester.pumpAndSettle();
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> tapText(WidgetTester tester, String text) =>
      tapOn(tester, find.text(text));

  Future<void> logIn(WidgetTester tester) async {
    await tester.enterText(field('Email'), email);
    await tester.enterText(field('Password'), 'password1');
    await tapOn(tester, button('Log in'));
  }

  Future<void> openSignUp(WidgetTester tester) async {
    await start(tester);
    await tapText(tester, 'New to BookEasy? Create an account');
    await tapText(tester, 'Customer');
    await tester.enterText(field('Name'), 'Sara');
    await tester.enterText(field('Email'), email);
    await tester.enterText(field('Password'), 'password1');
  }

  Future<void> signUp(WidgetTester tester) =>
      tapOn(tester, button('Create account'));

  Future<void> openServiceForm(WidgetTester tester) async {
    practice.setUp();
    await startAs(tester, 'owner');
    await tapText(tester, 'Add your first service');
    await tester.enterText(field('Name'), 'Cleaning');
    await tester.enterText(field('Price in PKR'), '10');
  }

  Future<void> save(WidgetTester tester) => tapOn(tester, button('Save'));

  bool hasFocus(WidgetTester tester, String label) => tester
      .widget<EditableText>(
        find.descendant(of: field(label), matching: find.byType(EditableText)),
      )
      .focusNode
      .hasFocus;

  // Every code, on a screen where it can happen. The rest use the service form.
  final onLogIn = {'WRONG_LOGIN': 'Wrong email or password.'};
  final onSignUp = {'EMAIL_TAKEN': 'An account with this email already exists'};
  final leavesPage = {
    'LOGIN_REQUIRED': 'Please log in.',
    'SESSION_EXPIRED': 'Your login has expired. Please log in again.',
    'BUSINESS_NOT_SET_UP': 'Tell us about your practice',
  };
  for (final MapEntry(key: code, value: status) in documentedCodes().entries) {
    testWidgets('$code is explained on a screen', (tester) async {
      final answer = FakeBackend.error(status, code);
      String text;
      if (onLogIn[code] case final message?) {
        text = message;
        await start(tester);
        backend.forced = answer;
        await logIn(tester);
      } else if (onSignUp[code] case final message?) {
        text = message;
        await openSignUp(tester);
        backend.forced = answer;
        await signUp(tester);
      } else {
        text = switch (code) {
          'INVALID_INPUT' => 'From server',
          'LIMIT_REACHED' => serviceLimitMessage,
          _ => leavesPage[code] ?? codeMessage(ApiErrorCode.parse(code)),
        };
        await openServiceForm(tester);
        backend.intercept = (request) =>
            request.method == 'POST' ? answer : null;
        await save(tester);
      }
      expect(find.textContaining(text), findsOneWidget);
      expect(
        find.textContaining('From server'),
        code == 'INVALID_INPUT' ? findsOneWidget : findsNothing,
      );
      if (leavesPage.containsKey(code)) {
        expect(find.text('Add service'), findsNothing);
      }
    });
  }

  group('wrong fields', () {
    testWidgets('sign up shows all at once and clears each on change', (
      tester,
    ) async {
      await openSignUp(tester);
      backend.forced = FakeBackend.error(
        400,
        'INVALID_INPUT',
        fields: {
          'role': 'Bad role',
          'name': 'Bad name',
          'email': 'Bad email',
          'password': 'Bad password',
        },
      );
      await signUp(tester);
      for (final name in ['role', 'name', 'email', 'password']) {
        expect(find.text('Bad $name'), findsOneWidget);
      }
      expect(find.text(checkFieldsMessage), findsOneWidget);
      expect(find.text('From server'), findsNothing);

      await tester.enterText(field('Email'), 'other@example.com');
      await tester.pumpAndSettle();
      expect(find.text('Bad email'), findsNothing);
      expect(find.text('Bad name'), findsOneWidget);
      await tapText(tester, 'Business owner');
      expect(find.text('Bad role'), findsNothing);

      expect(find.text(checkFieldsMessage), findsOneWidget);
      await tester.enterText(field('Name'), 'Sara K');
      await tester.enterText(field('Password'), 'password2');
      await tester.pumpAndSettle();
      expect(find.text(checkFieldsMessage), findsNothing);

      // The refused values may be fine now, so they can be sent again.
      backend.forced = null;
      await signUp(tester);
      expect(find.text('Set up your practice'), findsOneWidget);
    });

    testWidgets('the first one gets the focus and is announced', (
      tester,
    ) async {
      await openSignUp(tester);
      backend.forced = FakeBackend.error(
        400,
        'INVALID_INPUT',
        fields: {'password': 'Bad password', 'email': 'Bad email'},
      );
      await signUp(tester);
      expect(hasFocus(tester, 'Email'), isTrue, reason: 'the first on screen');
      expect(
        tester.takeAnnouncements().map((said) => said.message),
        contains('Bad email'),
      );
    });

    testWidgets('mistakes found by the app get the focus too', (tester) async {
      await openSignUp(tester);
      await tester.enterText(field('Name'), '');
      await signUp(tester);
      expect(hasFocus(tester, 'Name'), isTrue);
      expect(find.text(checkFieldsMessage), findsNothing);
      expect(backend.requests, isEmpty);
    });

    testWidgets('typing clears a mistake without finding a new one', (
      tester,
    ) async {
      await start(tester);
      await tapOn(tester, button('Log in'));
      expect(find.text('Enter your email'), findsOneWidget);
      await tester.enterText(field('Email'), 'n');
      await tester.pumpAndSettle();
      expect(find.text('Enter your email'), findsNothing);
      expect(find.text('Enter a valid email address'), findsNothing);
      expect(find.text('Enter your password'), findsOneWidget);
    });

    testWidgets('one without a field is shown in the message', (tester) async {
      await openSignUp(tester);
      backend.forced = FakeBackend.error(
        400,
        'INVALID_INPUT',
        fields: {'email': 'Bad email', 'country': 'Choose a country'},
      );
      await signUp(tester);
      expect(find.text('Bad email'), findsOneWidget);
      expect(find.text('Choose a country'), findsOneWidget);
    });

    testWidgets('log in', (tester) async {
      await start(tester);
      backend.forced = FakeBackend.error(
        400,
        'INVALID_INPUT',
        fields: {'email': 'Bad email', 'password': 'Bad password'},
      );
      await logIn(tester);
      expect(find.text('Bad email'), findsOneWidget);
      expect(find.text('Bad password'), findsOneWidget);
    });

    testWidgets('code', (tester) async {
      await startAs(tester, 'customer');
      await tapText(tester, 'Have a code?');
      await tester.enterText(field('Practice code'), 'ABC234');
      backend.forced = FakeBackend.error(
        400,
        'INVALID_INPUT',
        fields: {'code': 'Bad code'},
      );
      await tapOn(tester, button('Find practice'));
      expect(find.text('Bad code'), findsOneWidget);
      expect(hasFocus(tester, 'Practice code'), isTrue);
    });

    final forms = {
      'practice': (
        ['name', 'address', 'timezone', 'currency'],
        (WidgetTester tester) async {
          await tapOn(
            tester,
            find.descendant(
              of: find.byType(NavigationBar),
              matching: find.text('Practice'),
            ),
          );
          await tapText(tester, 'Edit details');
        },
      ),
      'service': (
        ['name', 'durationMin', 'priceCents'],
        (WidgetTester tester) => tapText(tester, 'Cleaning'),
      ),
      'staff': (
        ['name', 'serviceIds'],
        (WidgetTester tester) async {
          await tapText(tester, 'Dr. Sara');
          await tapText(tester, 'Edit name and services');
        },
      ),
      'hours': (
        ['workingHours'],
        (WidgetTester tester) async {
          await tapText(tester, 'Dr. Sara');
          await tapText(tester, 'Set hours');
        },
      ),
      'days off': (
        ['startDate', 'endDate'],
        (WidgetTester tester) async {
          await tapText(tester, 'Dr. Sara');
          await tapText(tester, 'Add days off');
          await tapText(tester, 'First day off');
          await tapText(tester, 'OK');
        },
      ),
    };
    for (final MapEntry(key: name, value: (fields, open)) in forms.entries) {
      testWidgets('the $name form', (tester) async {
        practice
          ..setUp()
          ..addService('Cleaning')
          ..addStaff('Dr. Sara');
        await startAs(tester, 'owner');
        if (name case 'staff' || 'hours' || 'days off') {
          await tapOn(
            tester,
            find.descendant(
              of: find.byType(NavigationBar),
              matching: find.text('Staff'),
            ),
          );
        }
        await open(tester);
        backend.intercept = (request) => request.method == 'GET'
            ? null
            : FakeBackend.error(
                400,
                'INVALID_INPUT',
                fields: {for (final field in fields) field: 'Bad $field'},
              );
        await save(tester);
        for (final field in fields) {
          expect(find.text('Bad $field'), findsOneWidget);
        }
        expect(find.text('From server'), findsNothing);
        expect(
          FocusManager.instance.primaryFocus,
          isNot(isA<FocusScopeNode>()),
        );

        if (name == 'hours') {
          await tapOn(tester, find.text('Add hours').first);
          expect(find.text('Bad workingHours'), findsNothing);
        }
        backend.intercept = null;
        await save(tester);
        expect(button('Save'), findsNothing);
      });
    }
  });

  group('sign up without an answer', () {
    testWidgets('server off: says so, keeps everything, guesses nothing', (
      tester,
    ) async {
      await openSignUp(tester);
      backend.offline = true;
      await signUp(tester);
      expect(find.textContaining('could not reach BookEasy'), findsOneWidget);
      expect(find.textContaining('What you typed is still'), findsOneWidget);
      expect(find.textContaining('may already exist'), findsNothing);
      expect(find.text('Sara'), findsOneWidget);
      expect(find.text(email), findsOneWidget);

      backend.offline = false;
      await tapText(tester, 'Try again');
      expect(find.text('Find a dentist'), findsOneWidget);
    });

    testWidgets('a lost answer, then EMAIL_TAKEN, leads to Log in', (
      tester,
    ) async {
      await openSignUp(tester);
      backend.loseAnswer = (_) => true;
      await signUp(tester);
      expect(find.textContaining('got no answer'), findsOneWidget);
      expect(find.textContaining('may already exist'), findsOneWidget);

      backend.loseAnswer = null;
      await signUp(tester);
      expect(
        find.textContaining('It may be from your earlier try'),
        findsOneWidget,
      );
      await tapText(tester, 'Log in');
      expect(find.text('Welcome back to BookEasy.'), findsOneWidget);
      expect(find.text(email), findsOneWidget);
      expect(hasFocus(tester, 'Password'), isTrue);
      await tester.enterText(field('Password'), 'password1');
      await tapOn(tester, button('Log in'));
      expect(find.text('Find a dentist'), findsOneWidget);
    });

    testWidgets('another email is not said to have worked before', (
      tester,
    ) async {
      backend.addUser(email: 'omar@example.com');
      await openSignUp(tester);
      backend.offline = true;
      await signUp(tester);
      backend.offline = false;
      await tester.enterText(field('Email'), 'omar@example.com');
      await signUp(tester);
      expect(find.textContaining('already exists'), findsOneWidget);
      expect(find.textContaining('your earlier try'), findsNothing);
    });

    testWidgets('an account from long before is not called an earlier try', (
      tester,
    ) async {
      backend.addUser(password: 'other-password');
      await openSignUp(tester);
      backend.offline = true;
      await signUp(tester);
      backend.offline = false;
      await signUp(tester);
      expect(
        find.textContaining('may be from your earlier try, or from before'),
        findsOneWidget,
      );
      expect(find.textContaining('worked'), findsNothing);

      // The message was only about that email.
      await tester.enterText(field('Name'), 'Sara K');
      await tester.pumpAndSettle();
      expect(find.textContaining('already has an account'), findsOneWidget);
      await tester.enterText(field('Email'), 'new@example.com');
      await tester.pumpAndSettle();
      expect(find.textContaining('already has an account'), findsNothing);
    });

    testWidgets('database off', (tester) async {
      await openSignUp(tester);
      backend
        ..health = FakeBackend.error(503, 'DATABASE_UNAVAILABLE')
        ..intercept = (_) => throw http.ClientException('lost');
      await signUp(tester);
      expect(find.textContaining('switched on, but'), findsOneWidget);
    });
  });

  group('waiting after RATE_LIMITED', () {
    setUp(
      () => backend.forced = FakeBackend.error(
        429,
        'RATE_LIMITED',
        retryAfter: '90',
      ),
    );

    testWidgets('log in counts down and then works', (tester) async {
      final semantics = tester.ensureSemantics();
      await start(tester);
      await tester.enterText(field('Email'), email);
      await tester.enterText(field('Password'), 'password1');
      await tester.tap(button('Log in'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 10));
      expect(find.textContaining('Please wait 2 minutes.'), findsOneWidget);
      expect(find.text('Wait 1:30'), findsOneWidget);
      expect(
        find.bySemanticsLabel('Log in. You can do this in 2 minutes'),
        findsOneWidget,
      );
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).enabled,
        isFalse,
      );

      await tester.pump(const Duration(seconds: 40));
      expect(find.text('Wait 0:50'), findsOneWidget);
      expect(find.textContaining('Please wait 2 minutes.'), findsOneWidget);
      // The Enter key waits too.
      await tester.showKeyboard(field('Password'));
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(backend.requests, hasLength(1));

      await tester.pump(const Duration(seconds: 50));
      expect(find.text(canTryAgainMessage), findsOneWidget);
      backend
        ..forced = null
        ..addUser();
      await tapOn(tester, button('Log in'));
      expect(find.text('Find a dentist'), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('a page that could not load', (tester) async {
      final limited = backend.forced;
      backend.forced = null;
      backend.intercept = (request) =>
          request.url.path == '/api/practices' ? limited : null;
      await startAs(tester, 'customer');
      expect(find.textContaining('Wait 1:'), findsOneWidget);
      await tester.pump(const Duration(seconds: 91));
      backend.intercept = null;
      await tapText(tester, 'Try again');
      expect(find.text('No dentists yet'), findsOneWidget);
    });
  });

  group('server errors', () {
    for (final (status, code, text) in [
      (500, 'INTERNAL_ERROR', 'went wrong on our side'),
      (503, 'DATABASE_UNAVAILABLE', 'cannot use its data'),
    ]) {
      testWidgets('$code has a number that can be copied', (tester) async {
        backend.addUser();
        await start(tester);
        backend.forced = FakeBackend.error(status, code);
        await logIn(tester);
        expect(find.textContaining(text), findsOneWidget);
        expect(
          find.widgetWithText(SelectableText, 'Error number: k3f9x2ab'),
          findsOneWidget,
        );
        backend.forced = null;
        await tapText(tester, 'Try again');
        expect(find.text('Find a dentist'), findsOneWidget);
      });
    }

    testWidgets('503 for a new service may be saved, so no duplicate', (
      tester,
    ) async {
      await openServiceForm(tester);
      backend.loseAnswer = (request) => request.method == 'POST';
      var lists = 0;
      backend.intercept = (request) =>
          request.method == 'GET' &&
              request.url.path.endsWith('/services') &&
              lists++ == 0
          ? FakeBackend.error(503, 'DATABASE_UNAVAILABLE')
          : null;
      await save(tester);
      expect(find.textContaining('may already be saved'), findsOneWidget);
      backend.loseAnswer = null;
      await save(tester);
      expect(practice.services, hasLength(1));
      expect(find.text('30 min - PKR 10'), findsOneWidget);
    });
  });

  group('the session', () {
    testWidgets('a wrong password answer does not log out', (tester) async {
      await openServiceForm(tester);
      backend.forced = FakeBackend.error(401, 'WRONG_LOGIN');
      await save(tester);
      expect(find.text('Add service'), findsOneWidget);
      expect(store.token, isNotNull);
    });

    testWidgets('OWNERS_ONLY opens the area of the new role', (tester) async {
      await openServiceForm(tester);
      backend
        ..addUser() // The same account, now a customer.
        ..requests.clear();
      await save(tester);
      expect(backend.log.where((line) => line == 'GET /me'), hasLength(1));
      expect(find.text('Find a dentist'), findsOneWidget);
      expect(store.token, isNotNull);
    });

    testWidgets('OWNERS_ONLY for an owner keeps the form', (tester) async {
      await openServiceForm(tester);
      backend.intercept = (request) => request.method == 'POST'
          ? FakeBackend.error(403, 'OWNERS_ONLY')
          : null;
      backend.requests.clear();
      await save(tester);
      expect(backend.log.where((line) => line == 'GET /me'), hasLength(1));
      expect(find.text('Cleaning'), findsOneWidget);
      expect(find.text('Only practice owners can do this.'), findsOneWidget);
    });

    final htmlRefusal = http.Response('<html>Sign in to Wi-Fi</html>', 401);

    testWidgets('a 401 that is not ours keeps the saved login', (tester) async {
      backend.forced = htmlRefusal;
      await startAs(tester, 'customer');
      expect(find.textContaining('was not accepted'), findsOneWidget);
      expect(store.token, isNotNull);
      backend.forced = null;
      await tapText(tester, 'Try again');
      expect(find.text('Find a dentist'), findsOneWidget);
    });

    testWidgets('a 401 that is not ours keeps the form', (tester) async {
      await openServiceForm(tester);
      backend.forced = htmlRefusal;
      await save(tester);
      expect(find.textContaining('was not accepted'), findsOneWidget);
      expect(find.text('Cleaning'), findsOneWidget);
      expect(store.token, isNotNull);
    });

    testWidgets('a saved login that expired says why', (tester) async {
      store.token = 'old';
      backend.forced = FakeBackend.error(401, 'SESSION_EXPIRED');
      await start(tester);
      expect(find.textContaining('login has expired'), findsOneWidget);
      expect(store.token, isNull);
    });
  });

  for (final (address, shown) in [
    ('http://localhost:3100/api', findsOneWidget),
    ('https://example.com/api', findsNothing),
  ]) {
    testWidgets('the developer hint on screen at $address', (tester) async {
      backend = FakeBackend(address)..offline = true;
      await start(tester);
      await logIn(tester);
      expect(find.textContaining('could not reach BookEasy'), findsOneWidget);
      expect(find.textContaining('scripts/start.sh'), shown);
    });
  }

  for (final scale in [1.0, 2.0]) {
    testWidgets('long errors fit a small phone at text size $scale', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      backend = FakeBackend('http://localhost:3100/api')..offline = true;
      await start(tester);
      tester.view.physicalSize = const Size(320, 568);
      await logIn(tester);
      expect(find.textContaining('scripts/start.sh'), findsOneWidget);
      backend
        ..offline = false
        ..forced = FakeBackend.error(429, 'RATE_LIMITED', retryAfter: '5');
      await tapOn(tester, button('Log in'));
      expect(find.textContaining('Please wait 5 seconds.'), findsOneWidget);
      expect(find.textContaining('Wait 0:0'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(seconds: 6));
      expect(find.text(canTryAgainMessage), findsOneWidget);
    });

    testWidgets('a log in error is in view above the keyboard at text size '
        '$scale', (tester) async {
      const keyboard = FakeViewPadding(bottom: 250);
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      backend.addUser();
      await start(tester, size: const Size(320, 568));
      tester.view.viewInsets = keyboard;
      await tester.enterText(field('Email'), email);
      await tester.enterText(field('Password'), 'wrong');
      await tester.pumpAndSettle();
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      void expectInView() {
        final message = tester.getRect(find.text('Wrong email or password.'));
        expect(message.top, greaterThanOrEqualTo(0));
        expect(message.bottom, lessThanOrEqualTo(568 - 250));
      }

      expectInView();
      expect(hasFocus(tester, 'Password'), isTrue);
      // On a phone the keyboard closes and opens again.
      tester.view.viewInsets = FakeViewPadding.zero;
      await tester.pumpAndSettle();
      tester.view.viewInsets = keyboard;
      await tester.pumpAndSettle();
      expectInView();
    });
  }

  testWidgets('closing a page during its countdown is harmless', (
    tester,
  ) async {
    await startAs(tester, 'customer');
    await tapText(tester, 'Have a code?');
    await tester.enterText(field('Practice code'), 'ABC234');
    backend.forced = FakeBackend.error(429, 'RATE_LIMITED', retryAfter: '90');
    await tapOn(tester, button('Find practice'));
    expect(find.textContaining('Wait 1:'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.pump(const Duration(minutes: 2));
    expect(find.text('Find a dentist'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('leaving a form', () {
    Future<void> back(WidgetTester tester) async {
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    }

    testWidgets('after an unclear save does not say it was not saved', (
      tester,
    ) async {
      await openServiceForm(tester);
      backend.offline = true;
      await save(tester);
      // A clear answer to a later try says nothing about the first one.
      backend
        ..offline = false
        ..intercept = (request) => request.method == 'POST'
            ? FakeBackend.error(400, 'INVALID_INPUT')
            : null;
      await save(tester);
      await back(tester);
      expect(find.text(maybeSavedMessage), findsOneWidget);
      expect(find.text(notSavedMessage), findsNothing);
      await tapText(tester, 'Leave');
      expect(find.text('Add service'), findsNothing);
    });

    testWidgets('after a clear refusal says it was not saved', (tester) async {
      await openServiceForm(tester);
      backend.forced = FakeBackend.error(400, 'INVALID_INPUT');
      await save(tester);
      await back(tester);
      expect(find.text(notSavedMessage), findsOneWidget);
    });

    testWidgets('by logging out during set up', (tester) async {
      await startAs(tester, 'owner');
      await tester.enterText(field('Practice name'), 'Bright');
      await tester.enterText(field('Address'), '1 Main Road');
      await tapText(tester, 'Time zone');
      await tapText(tester, 'Asia/Karachi');
      await tapText(tester, 'Currency');
      await tapOn(tester, find.text('PKR - Pakistani rupee').last);
      backend.offline = true;
      await save(tester);
      await tapText(tester, 'Log out');
      expect(find.text(maybeSavedMessage), findsOneWidget);
    });
  });

  testWidgets('a badly formed API address does not load forever', (
    tester,
  ) async {
    backend = FakeBackend('http://[bad');
    await startAs(tester, 'customer');
    expect(find.textContaining('went wrong in the app'), findsOneWidget);
    expect(store.token, isNotNull);
  });

  testWidgets('a mistake in the app does not block the form', (tester) async {
    await start(tester);
    final oldPrint = debugPrint;
    debugPrint = (_, {wrapWidth}) {};
    backend.intercept = (_) => throw StateError('bug');
    await logIn(tester);
    debugPrint = oldPrint;
    expect(find.textContaining('went wrong in the app'), findsOneWidget);
    expect(button('Log in'), findsOneWidget);
  });

  testWidgets('a part that cannot be built shows a simple message', (
    tester,
  ) async {
    final oldBuilder = ErrorWidget.builder;
    ErrorWidget.builder = BrokenPart.new;
    await tester.pumpWidget(
      Builder(builder: (_) => throw StateError('secret')),
    );
    ErrorWidget.builder = oldBuilder;
    expect(tester.takeException(), isStateError);
    expect(find.text(brokenPartMessage), findsOneWidget);
    expect(find.textContaining('secret'), findsNothing);
  });
}
