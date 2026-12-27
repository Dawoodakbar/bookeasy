import 'dart:async';
import 'dart:convert';

import 'package:bookeasy/api/api_client.dart';
import 'package:bookeasy/api/api_error_code.dart';
import 'package:bookeasy/api/api_exception.dart';
import 'package:bookeasy/models/user.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'support/fake_backend.dart';

void main() {
  late FakeBackend backend;
  setUp(() => backend = FakeBackend());

  Matcher fails(ApiErrorKind kind, {int? status, ApiErrorCode? code}) =>
      throwsA(
        isA<ApiException>()
            .having((e) => e.kind, 'kind', kind)
            .having((e) => e.status, 'status', status)
            .having((e) => e.code, 'code', code),
      );

  test('sign up sends exactly the documented request', () async {
    final result = await backend.api.signUp(
      name: 'Zoë',
      email: 'zoe@example.com',
      password: 'password1',
      role: UserRole.owner,
    );

    final request = backend.requests.single;
    expect(request.method, 'POST');
    expect(request.url.toString(), 'http://fake/api/auth/signup');
    expect(request.headers['Content-Type'], startsWith('application/json'));
    expect(request.headers, isNot(contains('Authorization')));
    expect(jsonDecode(request.body), {
      'name': 'Zoë',
      'email': 'zoe@example.com',
      'password': 'password1',
      'role': 'owner',
    });
    expect(result.token, isNotEmpty);
    expect(result.user.name, 'Zoë');
    expect(result.user.role, UserRole.owner);
  });

  test('log in sends exactly the documented request', () async {
    backend.addUser();
    final result = await backend.api.logIn(
      email: 'sara@example.com',
      password: 'password1',
    );
    final request = backend.requests.single;
    expect(request.url.toString(), 'http://fake/api/auth/login');
    expect(request.headers, isNot(contains('Authorization')));
    expect(jsonDecode(request.body), {
      'email': 'sara@example.com',
      'password': 'password1',
    });
    expect(result.user.role, UserRole.customer);
  });

  test('me sends the bearer token', () async {
    backend.addUser();
    final token = FakeBackend.tokenFor('sara@example.com');
    expect((await backend.api.me(token)).name, 'Sara');
    expect(backend.requests.single.headers['Authorization'], 'Bearer $token');
  });

  test('reads the documented error code', () {
    backend.forced = FakeBackend.error(409, 'EMAIL_TAKEN');
    expect(
      backend.api.me('t'),
      fails(ApiErrorKind.rejected, status: 409, code: ApiErrorCode.emailTaken),
    );
  });

  test('copes with an error that is not JSON', () {
    backend.forced = http.Response('<html>Bad gateway</html>', 502);
    expect(backend.api.me('t'), fails(ApiErrorKind.rejected, status: 502));
  });

  test('reports a missing server', () {
    backend.offline = true;
    expect(backend.api.me('t'), fails(ApiErrorKind.unreachable));
  });

  test('gives up on a server that never answers', () {
    final client = ApiClient(
      baseUrl: 'http://fake',
      httpClient: MockClient((_) => Completer<http.Response>().future),
      timeout: const Duration(milliseconds: 10),
      healthTimeout: const Duration(milliseconds: 10),
    );
    expect(client.get('/me'), fails(ApiErrorKind.unreachable));
  });

  for (final (name, body) in [
    ('no user', '{}'),
    ('unknown role', '{"user":{"id":"1","name":"a","email":"b","role":"x"}}'),
  ]) {
    test('rejects a success answer with $name', () {
      backend.forced = http.Response(body, 200);
      expect(backend.api.me('t'), fails(ApiErrorKind.badResponse));
    });
  }

  test('rejects a log in answer without a token', () {
    backend.forced = http.Response(
      '{"user":{"id":"1","name":"a","email":"b","role":"owner"}}',
      200,
    );
    expect(
      backend.api.logIn(email: 'b', password: 'password1'),
      fails(ApiErrorKind.badResponse),
    );
  });
}
