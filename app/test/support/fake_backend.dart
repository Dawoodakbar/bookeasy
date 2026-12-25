import 'dart:async';
import 'dart:convert';

import 'package:bookeasy/api/api_client.dart';
import 'package:bookeasy/api/auth_api.dart';
import 'package:bookeasy/auth/auth_controller.dart';
import 'package:bookeasy/auth/token_store.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'fake_business.dart';

/// Follows docs/api.md, in memory. Feature 2 is in [FakeBusiness].
class FakeBackend {
  final requests = <http.Request>[];
  final _users = <String, Map<String, Object?>>{};

  bool offline = false;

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
    baseUrl: 'http://fake/api/',
    httpClient: MockClient(_handle),
  );
  late final api = AuthApi(client);

  List<String> get log => [
    for (final request in requests)
      '${request.method} ${request.url.path.substring('/api'.length)}',
  ];

  void addUser({
    String name = 'Sara',
    String email = 'sara@example.com',
    String password = 'password1',
    String role = 'customer',
  }) => _users[email] = {
    'id': 'id-$email',
    'name': name,
    'email': email,
    'role': role,
    'password': password,
  };

  static String tokenFor(String email) => 'token-$email';

  static http.Response error(
    int status,
    String code, {
    Object? message = 'From server',
  }) => json(status, {
    'error': {'code': code, 'message': message},
  });

  static http.Response json(int status, Object body) => http.Response(
    jsonEncode(body),
    status,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );

  static Map<String, Object?> _public(Map<String, Object?> user) =>
      {...user}..remove('password');

  Future<http.Response> _handle(http.Request request) async {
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
        );
        return json(201, {
          'token': tokenFor(email),
          'user': _public(_users[email]!),
        });
      case 'POST /api/auth/login':
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final user = _users[body['email']];
        if (user == null || user['password'] != body['password']) {
          return error(401, 'UNAUTHORIZED');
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
        return error(401, 'UNAUTHORIZED');
    }
    for (final user in _users.values) {
      final email = user['email']! as String;
      if (request.headers['Authorization'] == 'Bearer ${tokenFor(email)}') {
        return user['role'] == 'owner'
            ? businessOf(email).handle(request)
            : error(403, 'FORBIDDEN');
      }
    }
    return error(401, 'UNAUTHORIZED');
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
