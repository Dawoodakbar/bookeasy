import 'dart:convert';

import 'package:bookeasy/app.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import 'support/fake_backend.dart';

void main() {
  const email = 'sara@example.com';
  late FakeBackend backend;
  late FakeTokenStore store;

  setUp(() {
    backend = FakeBackend();
    store = FakeTokenStore();
  });

  Future<void> start(
    WidgetTester tester, {
    bool loggedIn = true,
    Size size = const Size(390, 844),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    if (loggedIn) store.token = FakeBackend.tokenFor(email);
    await tester.pumpWidget(
      BookEasyApp(auth: controllerFor(backend, store), client: backend.client),
    );
    await tester.pumpAndSettle();
  }

  Finder field(String label) => find.widgetWithText(TextFormField, label);

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> tapText(WidgetTester tester, String text) =>
      tap(tester, find.text(text));

  Future<void> openAccount(WidgetTester tester) =>
      tap(tester, find.byTooltip('Your account'));

  Map<String, Object?> body(http.Request request) =>
      jsonDecode(request.body) as Map<String, Object?>;

  http.Request lastPost() =>
      backend.requests.lastWhere((request) => request.method == 'POST');

  group('confirming the email', () {
    testWidgets('from the home page, and then the card is gone', (
      tester,
    ) async {
      backend.addUser(emailConfirmed: false);
      await start(tester);
      expect(find.text('Confirm your email'), findsOneWidget);
      await tapText(tester, 'Enter the code');
      expect(find.textContaining(email), findsOneWidget);

      await tapText(tester, 'Confirm');
      expect(find.text('Enter the 8 digits from the email'), findsOneWidget);

      await tester.enterText(field('Code from the email'), '8765 4321');
      await tapText(tester, 'Confirm');
      expect(find.text('Wrong code'), findsOneWidget);

      await tester.enterText(field('Code from the email'), '1234 5678');
      await tester.pumpAndSettle();
      expect(find.text('Wrong code'), findsNothing);
      await tapText(tester, 'Confirm');
      expect(body(lastPost()), {'code': '12345678'});
      expect(find.text('Hello, Sara'), findsOneWidget);
      expect(find.text('Your email is confirmed.'), findsOneWidget);
      expect(find.text('Confirm your email'), findsNothing);
      // The same login goes on.
      expect(store.token, FakeBackend.tokenFor(email));
      await openAccount(tester);
      expect(find.text('Email confirmed'), findsOneWidget);
    });

    testWidgets('a new code, and the wait before the next one', (tester) async {
      backend.addUser(emailConfirmed: false);
      await start(tester);
      await tapText(tester, 'Enter the code');
      await tapText(tester, 'Send a new code');
      expect(lastPost().url.path, '/api/account/email-code');
      expect(find.text('A new code is on its way.'), findsOneWidget);

      backend.forced = FakeBackend.error(429, 'RATE_LIMITED', retryAfter: '45');
      await tester.ensureVisible(find.text('Send a new code'));
      await tester.tap(find.text('Send a new code'));
      await tester.pump(const Duration(milliseconds: 500));
      expect(
        find.textContaining('You can ask for another in 45 seconds'),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('an owner can do it from the account page', (tester) async {
      backend.addUser(role: 'owner', emailConfirmed: false);
      await start(tester);
      expect(find.text('Set up your practice'), findsOneWidget);
      await openAccount(tester);
      await tapText(tester, 'Enter the code');
      await tester.enterText(field('Code from the email'), '12345678');
      await tapText(tester, 'Confirm');
      expect(find.text('Your account'), findsOneWidget);
      expect(find.text('Email confirmed'), findsOneWidget);
    });

    testWidgets('sign up shows the card', (tester) async {
      await start(tester, loggedIn: false);
      await tapText(tester, 'New to BookEasy? Create an account');
      await tapText(tester, 'Customer');
      await tester.enterText(field('Name'), 'Sara');
      await tester.enterText(field('Email'), email);
      await tester.enterText(field('Password'), 'password1');
      await tap(tester, find.widgetWithText(FilledButton, 'Create account'));
      expect(find.text('Confirm your email'), findsOneWidget);
    });
  });

  group('a forgotten password', () {
    Future<void> askCode(WidgetTester tester) async {
      await start(tester, loggedIn: false);
      await tester.enterText(field('Email'), email);
      await tapText(tester, 'Forgot your password?');
      // The typed email came along.
      await tapText(tester, 'Send code');
    }

    testWidgets('is replaced with a code, and logs in', (tester) async {
      backend.addUser(emailConfirmed: false);
      await askCode(tester);
      expect(body(lastPost()), {'email': email});
      expect(find.textContaining('If $email has an account'), findsOneWidget);

      await tapText(tester, 'Save and log in');
      expect(find.text('Enter the 8 digits from the email'), findsOneWidget);
      expect(find.text('Use at least 8 characters'), findsOneWidget);

      await tester.enterText(field('Code from the email'), '87654321');
      await tester.enterText(field('New password'), 'new password');
      await tapText(tester, 'Save and log in');
      expect(find.text('Wrong code'), findsOneWidget);

      await tester.enterText(field('Code from the email'), '1234 5678');
      await tapText(tester, 'Save and log in');
      expect(body(lastPost()), {
        'email': email,
        'code': '12345678',
        'password': 'new password',
      });
      expect(find.text('Hello, Sara'), findsOneWidget);
      expect(find.text('Confirm your email'), findsNothing);
      expect(store.token, FakeBackend.tokenFor(email));
    });

    testWidgets('looks the same for an email without an account', (
      tester,
    ) async {
      await askCode(tester);
      expect(find.textContaining('If $email has an account'), findsOneWidget);
      await tapText(tester, 'No email? Check the address or send again');
      expect(find.text('Send code'), findsOneWidget);
    });

    testWidgets('after a lost answer it says how to go on', (tester) async {
      backend.addUser();
      await askCode(tester);
      await tester.enterText(field('Code from the email'), '12345678');
      await tester.enterText(field('New password'), 'new password');
      backend.loseAnswer = (_) => true;
      await tapText(tester, 'Save and log in');
      expect(find.textContaining('may already be saved'), findsOneWidget);
      backend.loseAnswer = null;
      await tap(tester, find.widgetWithText(OutlinedButton, 'Log in'));
      await tester.enterText(field('Password'), 'new password');
      await tap(tester, find.widgetWithText(FilledButton, 'Log in'));
      expect(find.text('Hello, Sara'), findsOneWidget);
    });
  });

  group('logging out everywhere', () {
    testWidgets('asks first, and ends this login too', (tester) async {
      backend.addUser();
      await start(tester);
      await openAccount(tester);
      await tapText(tester, 'Log out everywhere');
      await tapText(tester, 'Cancel');
      expect(backend.log, ['GET /me', 'GET /practices']);

      await tapText(tester, 'Log out everywhere');
      await tap(tester, find.widgetWithText(TextButton, 'Log out everywhere'));
      expect(backend.log.last, 'POST /account/log-out-everywhere');
      expect(find.text('You are logged out on all devices.'), findsOneWidget);
      expect(store.token, isNull);
    });

    testWidgets('a problem is shown, and nothing is logged out', (
      tester,
    ) async {
      backend.addUser();
      await start(tester);
      await openAccount(tester);
      await tapText(tester, 'Log out everywhere');
      backend.offline = true;
      await tap(tester, find.widgetWithText(TextButton, 'Log out everywhere'));
      expect(find.textContaining('may still be logged in'), findsOneWidget);
      expect(store.token, isNotNull);
    });
  });

  group('deleting the account', () {
    Future<void> openDelete(WidgetTester tester) async {
      await start(tester);
      await openAccount(tester);
      await tapText(tester, 'Delete account');
    }

    final delete = find.text('Delete my account');

    testWidgets('needs the password, and then says goodbye', (tester) async {
      backend.addUser();
      await openDelete(tester);
      await tap(tester, delete);
      expect(find.text('Enter your password'), findsOneWidget);
      await tester.enterText(field('Password'), 'wrong');
      await tap(tester, delete);
      expect(find.text('This is not your password'), findsOneWidget);

      await tester.enterText(field('Password'), 'password1');
      await tap(tester, delete);
      expect(find.text('Your account is deleted.'), findsOneWidget);
      expect(store.token, isNull);
    });

    for (final (role, text) in [
      ('customer', 'Cancel them in My appointments'),
      ('owner', 'Cancel them in the calendar'),
    ]) {
      testWidgets('explains what is in the way for a $role', (tester) async {
        backend
          ..addUser(role: role)
          ..hasAppointments = true;
        await openDelete(tester);
        await tester.enterText(field('Password'), 'password1');
        await tap(tester, delete);
        expect(find.textContaining(text), findsOneWidget);
        expect(store.token, isNotNull);
      });
    }

    testWidgets('when it was already gone, the login just ends', (
      tester,
    ) async {
      backend.addUser();
      await openDelete(tester);
      await tester.enterText(field('Password'), 'password1');
      backend.loseAnswer = (_) => true;
      await tap(tester, delete);
      expect(find.textContaining('may already be deleted'), findsOneWidget);
      backend.loseAnswer = null;
      await tap(tester, delete);
      expect(find.text('Please log in.'), findsOneWidget);
    });
  });

  for (final size in const [Size(320, 568), Size(1280, 800)]) {
    testWidgets(
      'all pages fit and are labelled at ${size.width.toInt()} wide',
      (tester) async {
        final semantics = tester.ensureSemantics();
        Future<void> check() async {
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          await expectLater(tester, meetsGuideline(textContrastGuideline));
        }

        backend.addUser(emailConfirmed: false);
        await start(tester, size: size);
        await check();
        await openAccount(tester);
        await check();
        await tapText(tester, 'Enter the code');
        await check();
        await tester.pageBack();
        await tester.pumpAndSettle();
        await tapText(tester, 'Delete account');
        await check();
        await tester.pageBack();
        await tester.pumpAndSettle();
        await tapText(tester, 'Log out everywhere');
        await tap(
          tester,
          find.widgetWithText(TextButton, 'Log out everywhere'),
        );
        await tapText(tester, 'Forgot your password?');
        await tester.enterText(field('Email'), email);
        await check();
        await tapText(tester, 'Send code');
        await check();
        semantics.dispose();
      },
    );
  }
}
