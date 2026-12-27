import 'dart:async';

import 'package:bookeasy/auth/auth_controller.dart';
import 'package:bookeasy/auth/token_store.dart';
import 'package:bookeasy/config.dart';
import 'package:bookeasy/auth/validators.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'support/fake_backend.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final saved = FakeBackend.tokenFor('sara@example.com');
  late FakeBackend backend;
  setUp(() => backend = FakeBackend()..addUser());

  group('restore', () {
    test('without a token shows log in and calls nothing', () async {
      final auth = controllerFor(backend, FakeTokenStore());
      await auth.restore();
      expect(auth.state, isA<AuthSignedOut>());
      expect(backend.requests, isEmpty);
    });

    test('with a good token signs in', () async {
      final store = FakeTokenStore(saved);
      final auth = controllerFor(backend, store);
      await auth.restore();
      expect((auth.state as AuthSignedIn).user.name, 'Sara');
      expect(store.token, saved);
    });

    test('401 erases the token', () async {
      final store = FakeTokenStore('expired');
      final auth = controllerFor(backend, store);
      await auth.restore();
      expect(auth.state, isA<AuthSignedOut>());
      expect(store.token, isNull);
    });

    test('a network failure keeps the token, and a retry works', () async {
      backend.offline = true;
      final store = FakeTokenStore(saved);
      final auth = controllerFor(backend, store);
      await auth.restore();
      expect(auth.state, isA<AuthRestoreFailed>());
      expect(store.token, saved);

      backend.offline = false;
      await auth.restore();
      expect(auth.state, isA<AuthSignedIn>());
    });

    for (final response in [
      http.Response('oops', 500),
      http.Response('{}', 200),
    ]) {
      test('a broken ${response.statusCode} answer keeps the token', () async {
        backend.forced = response;
        final store = FakeTokenStore(saved);
        final auth = controllerFor(backend, store);
        await auth.restore();
        expect(auth.state, isA<AuthRestoreFailed>());
        expect(store.token, saved);
      });
    }

    test('unreadable storage shows an error', () async {
      final auth = controllerFor(backend, FakeTokenStore()..broken = true);
      await auth.restore();
      expect(auth.state, isA<AuthRestoreFailed>());
    });
  });

  test('storage errors are logged without their text', () async {
    final oldPrint = debugPrint;
    final lines = <String>[];
    debugPrint = (line, {wrapWidth}) => lines.add(line!);
    addTearDown(() => debugPrint = oldPrint);
    final store = FakeTokenStore(saved)..broken = true;
    final auth = controllerFor(backend, store);
    addTearDown(auth.dispose);
    await auth.restore();
    await auth.logIn(email: 'sara@example.com', password: 'password1');
    for (final what in ['reading the saved', 'saving the', 'erasing the']) {
      expect(lines, contains(contains('while $what')), reason: what);
    }
    expect(lines.join(), contains('UnsupportedError'));
    expect(lines.join(), isNot(contains('storage')));
    expect(lines.join(), isNot(contains(saved)));
  });

  test('log in still works when the token cannot be saved', () async {
    final auth = controllerFor(backend, FakeTokenStore()..broken = true);
    await auth.logIn(email: 'sara@example.com', password: 'password1');
    expect((auth.state as AuthSignedIn).savedOnDevice, isFalse);
  });

  test('log out erases the token, and says so when it cannot', () async {
    final store = FakeTokenStore(saved);
    final auth = controllerFor(backend, store);
    await auth.restore();

    store.broken = true;
    expect(await auth.logOut(), isFalse);
    expect(auth.state, isA<AuthSignedIn>());

    store.broken = false;
    expect(await auth.logOut(), isTrue);
    expect(auth.state, isA<AuthSignedOut>());
    expect(store.token, isNull);
  });

  test('unreadable storage can still reach log in', () async {
    final auth = controllerFor(backend, FakeTokenStore()..broken = true);
    await auth.restore();
    expect((auth.state as AuthRestoreFailed).storageFailed, isTrue);
    expect(await auth.logOut(), isTrue);
    expect(auth.state, isA<AuthSignedOut>());
  });

  test('an unsaved login can log out while storage is broken', () async {
    final auth = controllerFor(backend, FakeTokenStore()..broken = true);
    await auth.logIn(email: 'sara@example.com', password: 'password1');
    expect(await auth.logOut(), isTrue);
    expect(auth.state, isA<AuthSignedOut>());
  });

  test('logging out of an unsaved login still tries the delete', () async {
    final store = FakeTokenStore('old')..broken = true;
    final auth = controllerFor(backend, store);
    await auth.logIn(email: 'sara@example.com', password: 'password1');
    store.broken = false;
    await auth.logOut();
    expect(store.token, isNull);
  });

  group('a token of an earlier login', () {
    const first = 'token-first@example.com';

    test('is erased when the new one cannot be saved', () async {
      final store = FakeTokenStore(first)..failWrites = true;
      final auth = controllerFor(backend, store);
      await auth.logIn(email: 'sara@example.com', password: 'password1');
      expect(auth.state, isA<AuthSignedIn>());
      expect(store.token, isNull);
    });

    test('is erased later when storage works again', () {
      fakeAsync((async) {
        final store = FakeTokenStore(first)..broken = true;
        final auth = controllerFor(backend, store);
        auth.logIn(email: 'sara@example.com', password: 'password1');
        async.elapse(const Duration(seconds: 1));
        expect(auth.state, isA<AuthSignedIn>());
        async.elapse(AuthController.cleanUpInterval * 2);
        expect(store.token, first);

        store.broken = false;
        async.elapse(AuthController.cleanUpInterval);
        expect(store.token, isNull);
        expect(auth.state, isA<AuthSignedIn>());
        expect(async.pendingTimers, isEmpty);
      });
    });

    test('clean up never erases a newer token', () {
      fakeAsync((async) {
        final store = FakeTokenStore(first)..broken = true;
        final auth = controllerFor(backend, store);
        auth.restore();
        async.flushMicrotasks();
        auth.logOut(); // Forced, and the delete fails.
        async.flushMicrotasks();
        expect(auth.state, isA<AuthSignedOut>());

        store.broken = false;
        auth.logIn(email: 'sara@example.com', password: 'password1');
        async.elapse(AuthController.cleanUpInterval * 3);
        expect(store.token, saved);
      });
    });

    test('a slow delete does not erase a newer token', () {
      fakeAsync((async) {
        final store = FakeTokenStore(first)..broken = true;
        final auth = controllerFor(backend, store);
        auth.restore();
        async.flushMicrotasks();
        auth.logOut();
        async.flushMicrotasks();

        store.broken = false;
        final hold = store.holdDelete = Completer<void>();
        async.elapse(AuthController.cleanUpInterval); // The delete is stuck.
        auth.logIn(email: 'sara@example.com', password: 'password1');
        async.elapse(const Duration(seconds: 1));
        hold.complete();
        async.elapse(AuthController.cleanUpInterval * 2);
        expect(auth.state, isA<AuthSignedIn>());
        expect(store.token, saved);
      });
    });
  });

  group('race:', () {
    test('a late restore does not undo log out', () async {
      final store = FakeTokenStore(saved);
      final auth = controllerFor(backend, store);
      final hold = backend.hold = Completer<void>();
      final restoring = auth.restore();
      await pumpEventQueue();
      expect(backend.requests, hasLength(1));

      await auth.logOut();
      hold.complete();
      await restoring;
      expect(auth.state, isA<AuthSignedOut>());
      expect(store.token, isNull);
    });

    test('a late 401 does not undo a newer log in', () async {
      final store = FakeTokenStore('expired');
      final auth = controllerFor(backend, store);
      final hold = backend.hold = Completer<void>();
      final restoring = auth.restore();
      await pumpEventQueue();

      backend.hold = null;
      await auth.logIn(email: 'sara@example.com', password: 'password1');
      hold.complete();
      await restoring;
      expect(auth.state, isA<AuthSignedIn>());
      expect(store.token, saved);
    });

    test('a late log in does not undo log out', () async {
      final store = FakeTokenStore();
      final auth = controllerFor(backend, store);
      final hold = backend.hold = Completer<void>();
      final loggingIn = auth.logIn(
        email: 'sara@example.com',
        password: 'password1',
      );
      await pumpEventQueue();
      await auth.logOut();
      hold.complete();
      await loggingIn;
      expect(auth.state, isA<AuthSignedOut>());
      expect(store.token, isNull);
    });

    test('restore does nothing while a log out is running', () async {
      final store = FakeTokenStore(saved);
      final auth = controllerFor(backend, store);
      await auth.restore();
      final hold = store.holdDelete = Completer<void>();
      final loggingOut = auth.logOut();
      await auth.restore();
      expect(backend.requests, hasLength(1));
      hold.complete();
      await loggingOut;
      expect(auth.state, isA<AuthSignedOut>());
    });
  });

  test('SecureTokenStore writes, reads and deletes', () async {
    FlutterSecureStorage.setMockInitialValues({});
    const store = SecureTokenStore();
    expect(await store.read(), isNull);
    await store.write('abc');
    expect(await store.read(), 'abc');
    await store.delete();
    expect(await store.read(), isNull);
  });

  test('the default server address matches docs/api.md', () {
    expect(AppConfig.apiBaseUrl, 'http://localhost:3100/api');
  });

  test('validators', () {
    expect(validateName('  '), isNotNull);
    expect(validateName('Sara'), isNull);
    expect(validateEmail(''), isNotNull);
    expect(validateEmail('sara@'), isNotNull);
    expect(validateEmail(' sara@example.com '), isNull);
    expect(validateNewPassword('1234567'), isNotNull);
    expect(validateNewPassword('12345678'), isNull);
    expect(validateName('a' * 100), isNull);
    expect(validateName('a' * 101), isNotNull);
    expect(validateEmail('${'a' * 242}@example.com'), isNull);
    expect(validateEmail('${'a' * 243}@example.com'), isNotNull);
    expect(validateNewPassword('a' * 256), isNull);
    expect(validateNewPassword('a' * 257), isNotNull);
    expect(validateExistingPassword(''), isNotNull);
    expect(validateRole(null), isNotNull);
  });
}
