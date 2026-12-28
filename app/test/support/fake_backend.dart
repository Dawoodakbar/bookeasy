import 'dart:async';
import 'dart:convert';

import 'package:bookeasy/api/api_client.dart';
import 'package:bookeasy/api/auth_api.dart';
import 'package:bookeasy/auth/auth_controller.dart';
import 'package:bookeasy/auth/token_store.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'fake_appointments.dart';
import 'fake_business.dart';

/// Follows docs/api.md, in memory. Practices are in [FakeBusiness].
class FakeBackend {
  FakeBackend([this.baseUrl = 'http://fake/api/']);

  final String baseUrl;
  final requests = <http.Request>[];
  final _users = <String, Map<String, Object?>>{};

  /// Nothing answers, not even the health check.
  bool offline = false;

  /// What `GET /health` answers. These checks are not in [requests].
  http.Response health = json(200, {'status': 'ok'});
  int healthChecks = 0;

  /// When set, every request gets this answer.
  http.Response? forced;

  /// When set, requests wait for it.
  Completer<void>? hold;

  /// Answers matching requests before anything else. Return null to pass.
  http.Response? Function(http.Request request)? intercept;

  /// When set, matching requests do their work but the answer gets lost.
  bool Function(http.Request request)? loseAnswer;

  final _businesses = <String, FakeBusiness>{};
  FakeBusiness businessOf(String email) =>
      _businesses.putIfAbsent(email, FakeBusiness.new);

  late final client = ApiClient(
    baseUrl: baseUrl,
    httpClient: MockClient(_handle),
  );
  late final api = AuthApi(client);

  List<String> get log => [
    for (final request in requests)
      '${request.method} ${request.url.path.substring('/api'.length)}',
  ];

  /// Hides the checks whether customers can find the practice.
  void forgetRechecks() => requests.removeWhere(
    (request) => request.method == 'GET' && request.url.path == '/api/business',
  );

  void addUser({
    String name = 'Sara',
    String email = 'sara@example.com',
    String password = 'password1',
    String role = 'customer',
    bool emailConfirmed = true,
  }) => _users[email] = {
    'id': 'id-$email',
    'name': name,
    'email': email,
    'role': role,
    'emailConfirmed': emailConfirmed,
    'password': password,
  };

  /// The one code that works.
  static const code = '12345678';

  /// What `POST /account/delete` answers, for an account that cannot go yet.
  bool hasAppointments = false;

  static http.Response _wrong(String field, String message) =>
      error(400, 'INVALID_INPUT', message: message, fields: {field: message});

  /// Account safety in docs/api.md.
  http.Response? _account(String path, Json input, Json? user) {
    final isRight = input['code'] == code;
    switch (path) {
      case '/api/auth/forgot-password':
        return http.Response('', 204);
      case '/api/auth/reset-password':
        final owner = _users[input['email']];
        if (owner == null || !isRight) return _wrong('code', 'Wrong code');
        owner['password'] = input['password'];
        owner['emailConfirmed'] = true;
        return json(200, {
          'token': tokenFor('${owner['email']}'),
          'user': _public(owner),
        });
    }
    if (!path.startsWith('/api/account/')) return null;
    if (user == null) return error(401, 'LOGIN_REQUIRED');
    switch (path) {
      case '/api/account/confirm-email':
        if (!isRight) return _wrong('code', 'Wrong code');
        user['emailConfirmed'] = true;
        return json(200, {'user': _public(user)});
      case '/api/account/delete':
        if (input['password'] != user['password']) {
          return _wrong('password', 'This is not your password');
        }
        if (hasAppointments) return error(409, 'HAS_APPOINTMENTS');
        _users.remove(user['email']);
    }
    return http.Response('', 204);
  }

  Json? _userOf(http.Request request) => _users.values
      .where(
        (user) =>
            request.headers['Authorization'] ==
            'Bearer ${tokenFor('${user['email']}')}',
      )
      .firstOrNull;

  static String tokenFor(String email) => 'token-$email';

  static http.Response error(
    int status,
    String code, {
    Object? message = 'From server',
    Map<String, String>? fields,
    String requestId = 'k3f9x2ab',
    String? retryAfter,
  }) => json(
    status,
    {
      'error': {
        'code': code,
        'message': message,
        'requestId': requestId,
        'fields': ?fields,
      },
    },
    headers: {'retry-after': ?retryAfter},
  );

  static http.Response json(
    int status,
    Object body, {
    Map<String, String> headers = const {},
  }) => http.Response(
    jsonEncode(body),
    status,
    headers: {'content-type': 'application/json; charset=utf-8', ...headers},
  );

  static Map<String, Object?> _public(Map<String, Object?> user) =>
      {...user}..remove('password');

  Future<http.Response> _handle(http.Request request) async {
    if (request.url.path == '/api/health') {
      healthChecks++;
      return offline ? throw http.ClientException('Failed to fetch') : health;
    }
    requests.add(request);
    await hold?.future;
    if (offline) throw http.ClientException('Failed to fetch');
    if (intercept?.call(request) case final response?) return response;
    if (forced case final response?) return response;
    final response = _answer(request);
    if (loseAnswer?.call(request) ?? false) {
      throw http.ClientException('Connection lost');
    }
    return response;
  }

  http.Response _answer(http.Request request) {
    if (request.method == 'POST') {
      final answer = _account(
        request.url.path,
        jsonDecode(request.body) as Json,
        _userOf(request),
      );
      if (answer != null) return answer;
    }
    switch ('${request.method} ${request.url.path}') {
      case 'POST /api/auth/signup':
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final email = body['email'] as String;
        if (_users.containsKey(email)) return error(409, 'EMAIL_TAKEN');
        addUser(
          name: body['name'] as String,
          email: email,
          password: body['password'] as String,
          role: body['role'] as String,
          emailConfirmed: false,
        );
        return json(201, {
          'token': tokenFor(email),
          'user': _public(_users[email]!),
        });
      case 'POST /api/auth/login':
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final user = _users[body['email']];
        if (user == null || user['password'] != body['password']) {
          return error(401, 'WRONG_LOGIN');
        }
        return json(200, {
          'token': tokenFor(user['email']! as String),
          'user': _public(user),
        });
      case 'GET /api/me':
        for (final user in _users.values) {
          final token = tokenFor(user['email']! as String);
          if (request.headers['Authorization'] == 'Bearer $token') {
            return json(200, {'user': _public(user)});
          }
        }
        return error(401, 'LOGIN_REQUIRED');
    }
    for (final user in _users.values) {
      final email = user['email']! as String;
      if (request.headers['Authorization'] == 'Bearer ${tokenFor(email)}') {
        if (request.url.pathSegments.skip(1).first == 'practices') {
          return _practices(request.url);
        }
        if (request.url.pathSegments.skip(1).first == 'appointments') {
          return user['role'] == 'customer'
              ? FakeAppointments(_businesses.values, email).handle(request)
              : error(403, 'CUSTOMERS_ONLY');
        }
        return user['role'] == 'owner'
            ? businessOf(email).handle(request)
            : error(403, 'OWNERS_ONLY');
      }
    }
    return error(401, 'LOGIN_REQUIRED');
  }

  /// Open to every logged-in user.
  http.Response _practices(Uri url) {
    final open = _businesses.values.where((business) => business.bookable);
    http.Response one(
      bool Function(FakeBusiness business) test,
      http.Response Function(FakeBusiness business) answer,
    ) {
      final found = open.where(test).firstOrNull;
      return found == null ? error(404, 'PRACTICE_NOT_FOUND') : answer(found);
    }

    http.Response page(FakeBusiness business) =>
        json(200, {'practice': business.practice});

    switch (url.pathSegments.skip(2).toList()) {
      case []:
        final words = (url.queryParameters['search'] ?? '')
            .trim()
            .toLowerCase()
            .split(RegExp(r'\s+'));
        final found = [
          for (final business in open)
            if (words.every(
              '${business.summary['name']} ${business.summary['address']}'
                  .toLowerCase()
                  .contains,
            ))
              business.summary,
        ]..sort((a, b) => '${a['name']}'.compareTo('${b['name']}'));
        return json(200, {
          'practices': found.take(50).toList(),
          'hasMore': found.length > 50,
        });
      case ['by-code', final code]:
        return one((business) => business.code == code.toUpperCase(), page);
      case [final id]:
        return one((business) => business.details!['id'] == id, page);
      case [final id, 'slots']:
        return one(
          (business) => business.details!['id'] == id,
          (business) => business.slotsFor(url.queryParameters),
        );
    }
    return error(404, 'PATH_NOT_FOUND');
  }
}

class FakeTokenStore implements TokenStore {
  FakeTokenStore([this.token]);

  String? token;
  bool broken = false;
  bool failWrites = false;

  /// When set, deletes wait for it.
  Completer<void>? holdDelete;

  void _check() {
    // An Error, not an Exception, as the web plugin throws.
    if (broken) throw UnsupportedError('storage');
  }

  @override
  Future<String?> read() async {
    _check();
    return token;
  }

  @override
  Future<void> write(String token) async {
    _check();
    if (failWrites) throw UnsupportedError('storage');
    this.token = token;
  }

  @override
  Future<void> delete() async {
    await holdDelete?.future;
    _check();
    token = null;
  }
}

AuthController controllerFor(FakeBackend backend, FakeTokenStore store) =>
    AuthController(api: backend.api, tokenStore: store);
