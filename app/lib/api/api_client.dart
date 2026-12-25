import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'api_exception.dart';

/// Reads part of an answer with a model's `fromJson`, which throws a
/// [FormatException] when the data does not match docs/api.md.
T parseJson<T>(Object? json, T Function(Object? json) fromJson) {
  try {
    return fromJson(json);
  } on FormatException {
    throw const ApiException(ApiErrorKind.badResponse);
  }
}

List<T> parseJsonList<T>(Object? json, T Function(Object? json) fromJson) =>
    json is List
    ? [for (final item in json) parseJson(item, fromJson)]
    : throw const ApiException(ApiErrorKind.badResponse);

/// Sends JSON requests and turns every failure into an [ApiException].
class ApiClient {
  ApiClient({
    required String baseUrl,
    http.Client? httpClient,
    this.timeout = const Duration(seconds: 15),
  }) : _baseUrl = baseUrl.replaceFirst(RegExp(r'/+$'), ''),
       _http = httpClient ?? http.Client();

  final String _baseUrl;
  final http.Client _http;
  final Duration timeout;

  Future<Map<String, dynamic>> get(String path, {String? token}) =>
      _send('GET', path, token: token);

  Future<Map<String, dynamic>> post(
    String path,
    Map<String, Object?> body, {
    String? token,
  }) => _send('POST', path, body: body, token: token);

  Future<Map<String, dynamic>> put(
    String path,
    Map<String, Object?> body, {
    String? token,
  }) => _send('PUT', path, body: body, token: token);

  Future<void> delete(String path, {String? token}) =>
      _send('DELETE', path, token: token);

  Future<Map<String, dynamic>> _send(
    String method,
    String path, {
    Map<String, Object?>? body,
    String? token,
  }) async {
    final request = http.Request(method, Uri.parse('$_baseUrl$path'));
    request.headers['Accept'] = 'application/json';
    if (token != null) request.headers['Authorization'] = 'Bearer $token';
    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(body);
    }

    final http.Response response;
    try {
      response = await _http
          .send(request)
          .then(http.Response.fromStream)
          .timeout(timeout);
    } on Exception {
      // Covers TimeoutException, ClientException and socket errors.
      throw const ApiException(ApiErrorKind.unreachable);
    }

    final status = response.statusCode;
    if (status == 204) return const {};
    final json = _decode(response.bodyBytes);
    if (status < 200 || status >= 300) {
      final error = switch (json) {
        {'error': final Map<String, dynamic> error} => error,
        _ => const <String, dynamic>{},
      };
      final code = error['code'];
      final message = error['message'];
      throw ApiException(
        ApiErrorKind.rejected,
        status: status,
        code: code is String ? code : null,
        message: message is String ? message : null,
      );
    }
    if (json is! Map<String, dynamic>) {
      throw ApiException(ApiErrorKind.badResponse, status: status);
    }
    return json;
  }

  static Object? _decode(List<int> bytes) {
    try {
      return jsonDecode(utf8.decode(bytes));
    } on FormatException {
      return null;
    }
  }
}
