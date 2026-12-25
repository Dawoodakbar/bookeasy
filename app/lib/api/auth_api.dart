import '../models/user.dart';
import 'api_client.dart';
import 'api_exception.dart';

typedef AuthResult = ({String token, User user});

/// Feature 1 (accounts) in docs/api.md.
class AuthApi {
  const AuthApi(this._client);

  final ApiClient _client;

  Future<AuthResult> signUp({
    required String name,
    required String email,
    required String password,
    required UserRole role,
  }) async => _authResult(
    await _client.post('/auth/signup', {
      'name': name,
      'email': email,
      'password': password,
      'role': role.name,
    }),
  );

  Future<AuthResult> logIn({
    required String email,
    required String password,
  }) async => _authResult(
    await _client.post('/auth/login', {'email': email, 'password': password}),
  );

  Future<User> me(String token) async =>
      _user(await _client.get('/me', token: token));

  static AuthResult _authResult(Map<String, dynamic> json) {
    final token = json['token'];
    if (token is! String || token.isEmpty) {
      throw const ApiException(ApiErrorKind.badResponse);
    }
    return (token: token, user: _user(json));
  }

  static User _user(Map<String, dynamic> json) =>
      parseJson(json['user'], User.fromJson);
}
