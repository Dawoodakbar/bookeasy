import 'dart:async';
import 'dart:io';

import 'package:bookeasy/api/api_client.dart';
import 'package:bookeasy/api/api_error_code.dart';
import 'package:bookeasy/api/api_exception.dart';
import 'package:bookeasy/error_messages.dart';
import 'package:bookeasy/logic/retry_wait.dart';
import 'package:bookeasy/logic/unexpected_errors.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'support/fake_backend.dart';

/// The status and code of every row in the table of docs/api.md.
Map<String, int> documentedCodes() {
  final doc = File('../docs/api.md').readAsStringSync();
  final row = RegExp(r'^\| (\d{3}) \| ([^|]+) \|', multiLine: true);
  return {
    for (final match in row.allMatches(doc))
      for (final code in RegExp('`([A-Z_]+)`').allMatches(match[2]!))
        code[1]!: int.parse(match[1]!),
  };
}

void main() {
  group('codes', () {
    test('the app knows exactly the codes in docs/api.md', () {
      final documented = documentedCodes();
      expect(documented, hasLength(greaterThan(15)));
      expect(
        {for (final code in ApiErrorCode.values) ?code.wireName},
        {...documented.keys},
      );
    });

    test('every documented code has its own words', () {
      final general = codeMessage(ApiErrorCode.unknown);
      for (final MapEntry(key: name, value: status)
          in documentedCodes().entries) {
        final info = loadError(
          ApiException(
            ApiErrorKind.rejected,
            status: status,
            code: ApiErrorCode.parse(name),
          ),
        );
        expect(info.message, isNotEmpty, reason: name);
        expect(info.message, isNot(general), reason: name);
      }
    });

    for (final (status, text) in [
      (400, 'Some details were not accepted'),
      (401, 'This request was not accepted'),
      (403, 'not allowed'),
      (404, 'not there any more'),
      (409, 'Something changed'),
      (418, 'did not work'),
      (429, 'Too many tries'),
      (500, 'went wrong on our side'),
      (503, 'not available right now'),
    ]) {
      test('an unknown code falls back to the status $status', () async {
        final backend = FakeBackend()
          ..forced = FakeBackend.error(status, 'NEW_IN_2030');
        final error = await failure(backend.client);
        expect(error.code, ApiErrorCode.unknown);
        expect(loadError(error).message, contains(text));
        expect(error.endsSession, isFalse);
        expect(error.isGone, status == 404);
        expect(error.isUncertain, status >= 500);
      });
    }

    test('an answer that is not from our API may need an update', () async {
      for (final response in [
        http.Response('<html>Not here</html>', 404),
        http.Response('[]', 200),
        http.Response('<html>', 200),
      ]) {
        final backend = FakeBackend()..forced = response;
        final error = await failure(backend.client);
        expect(loadError(error).message, contains('may need an update'));
        expect(error.isGone, isFalse);
      }
    });

    test('a wrong password never ends a session', () {
      const error = ApiException(
        ApiErrorKind.rejected,
        status: 401,
        code: ApiErrorCode.wrongLogin,
      );
      expect(error.endsSession, isFalse);
    });

    test('odd fields and request IDs are ignored', () async {
      final backend = FakeBackend()
        ..forced = FakeBackend.json(400, {
          'error': {
            'code': 'INVALID_INPUT',
            'fields': {'email': ' Too long ', 'name': 7, 'role': ' '},
            'requestId': '<b>no</b>',
          },
        });
      final error = await failure(backend.client);
      expect(error.fields, {'email': 'Too long'});
      expect(error.requestId, isNull);
      expect(loadError(error).message, 'Too long');
    });
  });

  group('the wait of RATE_LIMITED', () {
    for (final (header, seconds, text) in [
      ('45', 45, 'wait 45 seconds.'),
      ('1', 1, 'wait 1 second.'),
      (' 61 ', 61, 'wait 2 minutes.'),
      ('999999', 3600, 'wait 60 minutes.'),
      ('0', null, 'wait a few minutes'),
      ('-5', null, 'wait a few minutes'),
      ('soon', null, 'wait a few minutes'),
      ('Fri, 25 Dec 2026 10:00:00 GMT', null, 'wait a few minutes'),
      (null, null, 'wait a few minutes'),
    ]) {
      test('Retry-After $header', () async {
        final backend = FakeBackend()
          ..forced = FakeBackend.error(429, 'RATE_LIMITED', retryAfter: header);
        final info = loadError(await failure(backend.client));
        expect(info.wait?.length.inSeconds, seconds);
        expect(info.message, contains(text));
      });
    }
  });

  group('the countdown', () {
    final start = DateTime(2027);
    RetryWaitTime wait(int seconds) => (
      length: Duration(seconds: seconds),
      until: start.add(Duration(seconds: seconds)),
    );

    test('catches up when the clock jumped ahead', () {
      fakeAsync((async) {
        var asleep = Duration.zero;
        final countdown = RetryWait(
          now: () => start.add(async.elapsed + asleep),
        )..start(wait(100));
        async.elapse(const Duration(seconds: 10));
        expect(countdown.secondsLeft, 90);
        asleep = const Duration(seconds: 60);
        async.elapse(const Duration(seconds: 1));
        expect(countdown.secondsLeft, 29);
        asleep = const Duration(minutes: 5);
        async.elapse(const Duration(seconds: 1));
        expect(countdown.isWaiting, isFalse);
        expect(async.pendingTimers, isEmpty);
      });
    });

    test('stops when its page closes', () {
      fakeAsync((async) {
        final countdown = RetryWait(now: () => start)..start(wait(100));
        expect(async.pendingTimers, hasLength(1));
        countdown.dispose();
        expect(async.pendingTimers, isEmpty);
      });
    });
  });

  group('no answer', () {
    ApiClient client(
      Future<http.Response> Function() answer,
      Future<http.Response> Function() health, {
      String baseUrl = 'https://example.com/api',
      List<String>? log,
    }) => ApiClient(
      baseUrl: baseUrl,
      timeout: const Duration(milliseconds: 20),
      healthTimeout: const Duration(milliseconds: 20),
      httpClient: MockClient((request) {
        log?.add(request.url.path);
        return request.url.path == '/api/health' ? health() : answer();
      }),
    );
    Future<http.Response> refused() async =>
        throw http.ClientException('Connection refused');
    Future<http.Response> silent() => Completer<http.Response>().future;
    Future<http.Response> healthy() async =>
        FakeBackend.json(200, {'status': 'ok'});
    Future<http.Response> databaseDown() async =>
        FakeBackend.error(503, 'DATABASE_UNAVAILABLE');
    Future<http.Response> proxy() async =>
        http.Response('<html>Unavailable</html>', 503);
    Future<http.Response> hotelWifi() async => http.Response('<html>', 200);

    for (final (name, answer, health, server, timedOut, text) in [
      (
        'server off',
        refused,
        refused,
        ServerCheck.unreachable,
        false,
        'It may be switched off, or this device may have no internet.',
      ),
      (
        'server hangs',
        silent,
        silent,
        ServerCheck.unreachable,
        true,
        'could not reach BookEasy in time',
      ),
      (
        'database off',
        refused,
        databaseDown,
        ServerCheck.databaseDown,
        false,
        'switched on, but it cannot use its data',
      ),
      (
        'one lost request',
        refused,
        healthy,
        ServerCheck.fine,
        false,
        'is working, but this request got no answer',
      ),
      (
        'one slow request',
        silent,
        healthy,
        ServerCheck.fine,
        true,
        'is working, but this request took too long',
      ),
      (
        'a 503 from something in between',
        refused,
        proxy,
        ServerCheck.unclear,
        false,
        'could not find out why',
      ),
      (
        'something else',
        refused,
        hotelWifi,
        ServerCheck.unclear,
        false,
        'could not find out why',
      ),
    ]) {
      test(name, () async {
        final log = <String>[];
        final error = await failure(client(answer, health, log: log));
        expect(error.kind, ApiErrorKind.unreachable);
        expect(error.noAnswer!.server, server);
        expect(error.noAnswer!.timedOut, timedOut);
        expect(error.isUncertain, isTrue);
        final info = loadError(error);
        expect(info.message, contains(text));
        expect(info.canRetry, isTrue);
        expect(info.developerHint, isNull);
        expect(log, ['/api/me', '/api/health'], reason: 'checked once');
      });
    }

    test('requests that fail together share one check', () async {
      final log = <String>[];
      final api = client(refused, silent, log: log);
      await Future.wait([failure(api), failure(api), failure(api)]);
      Iterable<String> checks() => log.where((path) => path == '/api/health');
      expect(checks(), hasLength(1));
      await failure(api);
      expect(checks(), hasLength(2), reason: 'an old answer is not used again');
    });

    test('a server that answers is not checked', () async {
      final backend = FakeBackend()
        ..forced = FakeBackend.error(500, 'INTERNAL_ERROR');
      await failure(backend.client);
      expect(backend.healthChecks, 0);
    });

    for (final (address, isLocal) in [
      ('http://localhost:3100/api', true),
      ('http://127.0.0.1:3100/api', true),
      ('http://[::1]:3100/api', true),
      ('https://example.com/api', false),
      ('https://localhost.example.com/api', false),
      ('http://192.168.1.5:3100/api', false),
    ]) {
      test('the hint for developers at $address', () async {
        final info = loadError(
          await failure(client(refused, refused, baseUrl: address)),
        );
        expect(
          info.developerHint,
          isLocal ? contains('scripts/start.sh') : isNull,
        );
        // Starting it would not help when it is already on.
        final database = await failure(
          client(refused, databaseDown, baseUrl: address),
        );
        expect(loadError(database).developerHint, isNull);
      });
    }
  });

  group('error numbers', () {
    test('are shown for errors that support can look up', () async {
      for (final (status, code, shown) in [
        (500, 'INTERNAL_ERROR', true),
        (503, 'DATABASE_UNAVAILABLE', true),
        (404, 'PATH_NOT_FOUND', true),
        (409, 'EMAIL_TAKEN', false),
        (400, 'INVALID_INPUT', false),
      ]) {
        final backend = FakeBackend()..forced = FakeBackend.error(status, code);
        final info = loadError(await failure(backend.client));
        expect(info.errorNumber, shown ? 'k3f9x2ab' : isNull, reason: code);
      }
    });

    test('no developer hint after the list was loaded', () {
      const cause = ApiException(
        ApiErrorKind.unreachable,
        noAnswer: (
          timedOut: false,
          server: ServerCheck.unreachable,
          isLocalServer: true,
        ),
      );
      ErrorInfo info({required bool checked}) =>
          saveError(UnconfirmedException(cause, checked: checked));
      expect(info(checked: true).developerHint, isNull);
      expect(info(checked: false).developerHint, isNotNull);
    });

    test('stay with a create that may be saved', () {
      const cause = ApiException(
        ApiErrorKind.rejected,
        status: 503,
        code: ApiErrorCode.databaseUnavailable,
        requestId: 'abcd1234',
      );
      final error = UnconfirmedException(cause, checked: false);
      expect(error.isUncertain, isTrue);
      final info = saveError(error);
      expect(info.message, codeMessage(ApiErrorCode.databaseUnavailable));
      expect(info.errorNumber, 'abcd1234');
      expect(info.detail, contains('not added twice'));
      expect(NotSentException(cause).isUncertain, isFalse);
    });
  });

  group('unexpected errors', () {
    const secret = FormatException('sara@example.com token-1');

    /// What is written, and whether the app says it handled the error.
    (String, bool) written({required bool debug}) {
      final oldPrint = debugPrint;
      final oldOnError = FlutterError.onError;
      final oldPlatform = PlatformDispatcher.instance.onError;
      final lines = <String>[];
      debugPrint = (line, {wrapWidth}) => lines.add(line!);
      try {
        FlutterError.resetErrorCount();
        handleUnexpectedErrors(debug: debug);
        FlutterError.onError!(
          const FlutterErrorDetails(
            exception: secret,
            library: 'widgets library',
          ),
        );
        final handled = PlatformDispatcher.instance.onError!(
          secret,
          StackTrace.current,
        );
        return (lines.join('\n'), handled);
      } finally {
        debugPrint = oldPrint;
        FlutterError.onError = oldOnError;
        PlatformDispatcher.instance.onError = oldPlatform;
      }
    }

    test('are written without their text in an app in use', () {
      final (text, handled) = written(debug: false);
      expect('Unexpected FormatException'.allMatches(text), hasLength(2));
      expect(text, contains('in widgets library'));
      expect(text, isNot(contains('sara@')));
      expect(text, isNot(contains('token-1')));
      expect(handled, isTrue);
    });

    test('are shown in full while building the app', () {
      final (text, handled) = written(debug: true);
      expect(text, contains('EXCEPTION CAUGHT BY WIDGETS LIBRARY'));
      expect(text, contains('sara@example.com'));
      expect(handled, isFalse, reason: 'Flutter then prints it');
    });
  });
}

Future<ApiException> failure(ApiClient client) async {
  try {
    await client.get('/me');
  } on ApiException catch (error) {
    return error;
  }
  fail('No error');
}
