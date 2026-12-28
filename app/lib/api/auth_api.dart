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

  /// Also works, and says nothing, when there is no such account.
  Future<void> forgotPassword(String email) =>
      _client.post('/auth/forgot-password', {'email': email});

  Future<AuthResult> resetPassword({
    required String email,
    required String code,
    required String password,
  }) async => _authResult(
    await _client.post('/auth/reset-password', {
      'email': email,
      'code': code,
      'password': password,
    }),
  );

  Future<void> sendEmailCode(String token) =>
      _client.post('/account/email-code', const {}, token: token);

  Future<User> confirmEmail(String token, String code) async => _user(
    await _client.post('/account/confirm-email', {'code': code}, token: token),
  );

  Future<void> logOutEverywhere(String token) =>
      _client.post('/account/log-out-everywhere', const {}, token: token);

  Future<void> deleteAccount(String token, String password) =>
      _client.post('/account/delete', {'password': password}, token: token);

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
