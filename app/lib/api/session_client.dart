import 'dart:async';

import 'api_client.dart';
import 'api_exception.dart';

/// Sends requests for one logged-in session, and reports every error, because
/// some change the whole session.
class SessionClient {
  const SessionClient(
    this._client, {
    required this._token,
    required this._onError,
  });

  final ApiClient _client;
  final String _token;
  final void Function(ApiException error) _onError;

  /// The same client, which also reports errors to [onError].
  SessionClient reportingTo(void Function(ApiException error) onError) =>
      SessionClient(
        _client,
        token: _token,
        onError: (error) {
          _onError(error);
          onError(error);
        },
      );

  Future<Map<String, dynamic>> get(String path) =>
      _watch(_client.get(path, token: _token));

  Future<Map<String, dynamic>> post(String path, Map<String, Object?> body) =>
      _watch(_client.post(path, body, token: _token));

  Future<Map<String, dynamic>> put(String path, Map<String, Object?> body) =>
      _watch(_client.put(path, body, token: _token));

  Future<void> delete(String path) =>
      _watch(_client.delete(path, token: _token));

  Future<T> _watch<T>(Future<T> request) async {
    try {
      return await request;
    } on ApiException catch (error) {
      _onError(error);
      rethrow;
    }
  }
}
