import 'dart:async';
import 'dart:convert';

import 'package:bookeasy/app.dart';
import 'package:bookeasy/auth/auth_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_backend.dart';

void main() {
  final saved = FakeBackend.tokenFor('sara@example.com');
  late FakeBackend backend;
  late FakeTokenStore store;

  setUp(() {
    backend = FakeBackend();
    store = FakeTokenStore();
  });

  Future<void> start(WidgetTester tester, {Size size = const Size(390, 844)}) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    return tester.pumpWidget(
      BookEasyApp(auth: controllerFor(backend, store), client: backend.client),
    );
  }

  Finder field(String label) => find.widgetWithText(TextFormField, label);

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.tap(finder);
  }

  Future<void> fillLogIn(
    WidgetTester tester, {
    String password = 'password1',
  }) async {
    await tester.enterText(field('Email'), ' sara@example.com ');
    await tester.enterText(field('Password'), password);
  }

  final logIn = find.widgetWithText(FilledButton, 'Log in');
  final createAccount = find.widgetWithText(FilledButton, 'Create account');

  Future<void> openSignUp(WidgetTester tester) async {
    await start(tester);
    await tester.pumpAndSettle();
    await tap(tester, find.text('New to BookEasy? Create an account'));
    await tester.pumpAndSettle();
  }

  Future<void> fillSignUp(WidgetTester tester, String role) async {
    await tap(tester, find.text(role));
    await tester.enterText(field('Name'), 'Sara');
    await tester.enterText(field('Email'), 'sara@example.com');
    await tester.enterText(field('Password'), 'password1');
  }

  for (final (role, home) in [
    ('customer', 'Customer account'),
    ('owner', 'Set up your practice'),
  ]) {
    testWidgets('log in as $role, then log out', (tester) async {
      backend.addUser(role: role);
      await start(tester);
      await tester.pumpAndSettle();
      await fillLogIn(tester);
      await tap(tester, logIn);
      await tester.pumpAndSettle();

      expect(find.text(home), findsOneWidget);
      expect(store.token, saved);

      await tap(tester, find.text('Log out'));
      await tester.pumpAndSettle();
      expect(logIn, findsOneWidget);
      expect(store.token, isNull);
    });
  }

  for (final (label, role, home) in [
    ('Customer', 'customer', 'Customer account'),
    ('Business owner', 'owner', 'Set up your practice'),
  ]) {
    testWidgets('sign up as $role', (tester) async {
      await openSignUp(tester);
      await fillSignUp(tester, label);
      await tap(tester, createAccount);
      await tester.pumpAndSettle();

      expect(find.text(home), findsOneWidget);
      expect(createAccount, findsNothing);
      expect(jsonDecode(backend.requests.first.body)['role'], role);
      expect(store.token, saved);
    });
  }

  testWidgets('log in checks fields before calling the server', (tester) async {
    await start(tester);
    await tester.pumpAndSettle();
    await tap(tester, logIn);
    await tester.pumpAndSettle();
    expect(find.text('Enter your email'), findsOneWidget);
    expect(find.text('Enter your password'), findsOneWidget);
    expect(backend.requests, isEmpty);
  });

  testWidgets('sign up checks fields before calling the server', (
    tester,
  ) async {
    await openSignUp(tester);
    await tester.enterText(field('Email'), 'nope');
    await tester.enterText(field('Password'), '1234567');
    await tap(tester, createAccount);
    await tester.pumpAndSettle();
    expect(find.text('Choose how you will use BookEasy'), findsOneWidget);
    expect(find.text('Enter your name'), findsOneWidget);
    expect(find.text('Enter a valid email address'), findsOneWidget);
    expect(find.text('Use at least 8 characters'), findsOneWidget);
    expect(backend.requests, isEmpty);
  });

  testWidgets('wrong login shows a friendly error and allows another try', (
    tester,
  ) async {
    backend.addUser();
    await start(tester);
    await tester.pumpAndSettle();
    await fillLogIn(tester, password: 'wrong');
    await tap(tester, logIn);
    await tester.pumpAndSettle();
    expect(find.text('Wrong email or password.'), findsOneWidget);
    expect(store.token, isNull);

    await fillLogIn(tester);
    await tap(tester, logIn);
    await tester.pumpAndSettle();
    expect(find.text('Hello, Sara'), findsOneWidget);
  });

  testWidgets('sign up shows taken email, bad input and no server', (
    tester,
  ) async {
    backend.addUser();
    await openSignUp(tester);
    await fillSignUp(tester, 'Customer');
    await tap(tester, createAccount);
    await tester.pumpAndSettle();
    expect(
      find.textContaining('An account with this email already exists'),
      findsOneWidget,
    );

    backend.forced = FakeBackend.error(400, 'INVALID_INPUT', message: null);
    await tap(tester, createAccount);
    await tester.pumpAndSettle();
    expect(find.textContaining('details were not accepted'), findsOneWidget);

    backend.offline = true;
    await tap(tester, createAccount);
    await tester.pumpAndSettle();
    expect(
      find.text(
        "We didn't get an answer from BookEasy. Your account may have been "
        'created, so try logging in first.',
      ),
      findsOneWidget,
    );
    expect(find.text('Sara'), findsOneWidget, reason: 'form is kept');
  });

  for (final (status, code, message) in [
    (429, 'RATE_LIMITED', 'Too many tries. Please wait and try again.'),
    (500, 'INTERNAL_ERROR', 'Something went wrong on our side.'),
  ]) {
    testWidgets('$code is shown on log in and sign up', (tester) async {
      backend.forced = FakeBackend.error(status, code);
      await start(tester);
      await tester.pumpAndSettle();
      await fillLogIn(tester);
      await tap(tester, logIn);
      await tester.pumpAndSettle();
      expect(find.textContaining(message), findsOneWidget);

      await tap(tester, find.text('New to BookEasy? Create an account'));
      await tester.pumpAndSettle();
      await fillSignUp(tester, 'Customer');
      await tap(tester, createAccount);
      await tester.pumpAndSettle();
      expect(find.textContaining(message), findsOneWidget);
    });
  }

  for (final (name, message, shown) in [
    ('a short', 'Email is too long', 'Email is too long'),
    ('no', null, 'Some details were not accepted'),
    ('a blank', '  ', 'Some details were not accepted'),
    ('a huge', 'x' * 201, 'Some details were not accepted'),
  ]) {
    testWidgets('INVALID_INPUT with $name server message', (tester) async {
      backend.forced = FakeBackend.error(
        400,
        'INVALID_INPUT',
        message: message,
      );
      await start(tester);
      await tester.pumpAndSettle();
      await fillLogIn(tester);
      await tap(tester, logIn);
      await tester.pumpAndSettle();
      expect(find.textContaining(shown), findsOneWidget);
    });
  }

  testWidgets('other errors never show the server message', (tester) async {
    backend.forced = FakeBackend.error(500, 'INTERNAL_ERROR');
    await start(tester);
    await tester.pumpAndSettle();
    await fillLogIn(tester);
    await tap(tester, logIn);
    await tester.pumpAndSettle();
    expect(find.text('From server'), findsNothing);
  });

  testWidgets('log in without a server keeps the normal message', (
    tester,
  ) async {
    backend.offline = true;
    await start(tester);
    await tester.pumpAndSettle();
    await fillLogIn(tester);
    await tap(tester, logIn);
    await tester.pumpAndSettle();
    expect(find.textContaining('could not reach BookEasy'), findsOneWidget);
  });

  bool passwordHasFocus(WidgetTester tester) => tester
      .widget<EditableText>(
        find.descendant(
          of: field('Password'),
          matching: find.byType(EditableText),
        ),
      )
      .focusNode
      .hasFocus;

  testWidgets('Enter works again after a failed log in', (tester) async {
    backend.addUser();
    await start(tester);
    await tester.pumpAndSettle();
    await fillLogIn(tester, password: 'wrong');
    for (var tries = 1; tries <= 2; tries++) {
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(backend.requests, hasLength(tries));
      expect(passwordHasFocus(tester), isTrue);
    }
  });

  testWidgets('Enter works again after a failed sign up', (tester) async {
    backend.addUser();
    await openSignUp(tester);
    await fillSignUp(tester, 'Customer');
    for (var tries = 1; tries <= 2; tries++) {
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(backend.requests, hasLength(tries));
      expect(passwordHasFocus(tester), isTrue);
    }
  });

  testWidgets('sign up sends only once and blocks Back while running', (
    tester,
  ) async {
    await openSignUp(tester);
    await fillSignUp(tester, 'Customer');
    final hold = backend.hold = Completer<void>();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(find.text('Creating account...'), findsOneWidget);

    await tester.showKeyboard(field('Password'));
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tap(tester, find.byType(FilledButton));
    await tester.pump();
    expect(backend.requests, hasLength(1));

    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Creating account...'), findsOneWidget);

    hold.complete();
    await tester.pumpAndSettle();
    expect(find.text('Hello, Sara'), findsOneWidget);
  });

  testWidgets('Back leaves sign up when nothing is running', (tester) async {
    await openSignUp(tester);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(createAccount, findsNothing);
    expect(logIn, findsOneWidget);
  });

  testWidgets('unreadable storage offers Log in again', (tester) async {
    store.broken = true;
    await start(tester);
    await tester.pumpAndSettle();
    expect(find.text('Retry'), findsOneWidget);
    expect(find.text('You have not been logged out.'), findsNothing);
    await tap(tester, find.text('Log in again'));
    await tester.pumpAndSettle();
    expect(logIn, findsOneWidget);

    store.broken = false; // Lets the clean up finish.
    await tester.pump(AuthController.cleanUpInterval);
  });

  testWidgets('Retry and Log out are disabled while logging out', (
    tester,
  ) async {
    backend.offline = true;
    store.token = saved;
    await start(tester);
    await tester.pumpAndSettle();
    final hold = store.holdDelete = Completer<void>();
    await tap(tester, find.text('Log out'));
    await tester.pump();

    bool enabled(String label) => tester
        .widget<ButtonStyleButton>(
          find.ancestor(
            of: find.text(label),
            matching: find.bySubtype<ButtonStyleButton>(),
          ),
        )
        .enabled;
    expect(enabled('Retry'), isFalse);
    expect(enabled('Log out'), isFalse);

    hold.complete();
    await tester.pumpAndSettle();
    expect(logIn, findsOneWidget);
  });

  testWidgets('keyboard submit shows loading and sends only once', (
    tester,
  ) async {
    backend.addUser();
    await start(tester);
    await tester.pumpAndSettle();
    await fillLogIn(tester);
    final hold = backend.hold = Completer<void>();

    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(find.text('Logging in...'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    await tester.showKeyboard(field('Password'));
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.tap(find.byType(FilledButton));
    await tester.pump();
    expect(backend.requests, hasLength(1));

    hold.complete();
    await tester.pumpAndSettle();
    expect(find.text('Hello, Sara'), findsOneWidget);
  });

  testWidgets('start shows loading, then the saved session', (tester) async {
    backend.addUser();
    store.token = saved;
    final hold = backend.hold = Completer<void>();
    await start(tester);
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    hold.complete();
    await tester.pumpAndSettle();
    expect(find.text('Hello, Sara'), findsOneWidget);
  });

  testWidgets('start with an expired token shows log in', (tester) async {
    store.token = 'expired';
    await start(tester);
    await tester.pumpAndSettle();
    expect(logIn, findsOneWidget);
    expect(store.token, isNull);
  });

  testWidgets('start without a connection keeps the token and retries', (
    tester,
  ) async {
    backend
      ..addUser()
      ..offline = true;
    store.token = saved;
    await start(tester);
    await tester.pumpAndSettle();
    expect(find.textContaining('could not reach BookEasy'), findsOneWidget);
    expect(store.token, saved);

    backend.offline = false;
    await tap(tester, find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('Hello, Sara'), findsOneWidget);
  });

  testWidgets('log out failure is shown', (tester) async {
    backend.addUser();
    store.token = saved;
    await start(tester);
    await tester.pumpAndSettle();
    store.broken = true;
    await tap(tester, find.text('Log out'));
    await tester.pumpAndSettle();
    expect(find.textContaining('could not log you out'), findsOneWidget);
    expect(find.text('Hello, Sara'), findsOneWidget);
  });

  for (final size in const [Size(320, 568), Size(1280, 800)]) {
    testWidgets('fits and is labelled at ${size.width.toInt()} wide', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await start(tester, size: size);
      await tester.pumpAndSettle();
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      await tap(tester, find.text('New to BookEasy? Create an account'));
      await tester.pumpAndSettle();
      expect(createAccount, findsOneWidget);
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      semantics.dispose();
    });
  }
}
