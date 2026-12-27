import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'api_error_code.dart';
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

/// Such as `/practices/1/slots?days=7`.
String apiPath(List<String> segments, [Map<String, String> query = const {}]) =>
    '/${segments.map(Uri.encodeComponent).join('/')}'
    '${query.isEmpty ? '' : '?${Uri(queryParameters: query).query}'}';

/// Sends JSON requests and turns every failure into an [ApiException].
class ApiClient {
  ApiClient({
    required String baseUrl,
    http.Client? httpClient,
    this.timeout = const Duration(seconds: 15),
    this.healthTimeout = const Duration(seconds: 4),
  }) : _baseUrl = baseUrl.replaceFirst(RegExp(r'/+$'), ''),
       _http = httpClient ?? http.Client();

  final String _baseUrl;
  final http.Client _http;
  final Duration timeout;

  /// Short, because the user is already waiting for a failed request.
  final Duration healthTimeout;

  /// A wrong or endless `Retry-After` must not lock a button for hours.
  static const _longestWait = Duration(hours: 1);

  static final _requestId = RegExp(r'^[A-Za-z0-9]{1,32}$');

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
    } on TimeoutException {
      throw await _unanswered(timedOut: true);
    } on Exception {
      // Covers ClientException and socket errors.
      throw await _unanswered(timedOut: false);
    }

    final status = response.statusCode;
    if (status == 204) return const {};
    final json = _decode(response.bodyBytes);
    if (status < 200 || status >= 300) throw _rejected(response, json);
    if (json is! Map<String, dynamic>) {
      throw ApiException(ApiErrorKind.badResponse, status: status);
    }
    return json;
  }

  static ApiException _rejected(http.Response response, Object? json) {
    final error = switch (json) {
      {'error': final Map<String, dynamic> error} => error,
      _ => const <String, dynamic>{},
    };
    return ApiException(
      ApiErrorKind.rejected,
      status: response.statusCode,
      code: switch (error['code']) {
        final String code => ApiErrorCode.parse(code),
        _ => null,
      },
      message: switch (error['message']) {
        final String message => message,
        _ => null,
      },
      fields: switch (error['fields']) {
        final Map<String, dynamic> fields => {
          for (final MapEntry(:key, :value) in fields.entries)
            if (value is String && value.trim().isNotEmpty) key: value.trim(),
        },
        _ => const {},
      },
      requestId: switch (error['requestId']) {
        final String id when _requestId.hasMatch(id) => id,
        _ => null,
      },
      wait: _waitTime(response.headers['retry-after']),
    );
  }

  /// Null when the header is missing or is not a number of seconds.
  static RetryWaitTime? _waitTime(String? header) {
    final seconds = int.tryParse(header?.trim() ?? '');
    if (seconds == null || seconds <= 0) return null;
    final length = seconds > _longestWait.inSeconds
        ? _longestWait
        : Duration(seconds: seconds);
    return (length: length, until: DateTime.now().add(length));
  }

  Future<ApiException> _unanswered({required bool timedOut}) async =>
      ApiException(
        ApiErrorKind.unreachable,
        noAnswer: (
          timedOut: timedOut,
          server: await _checkServer(),
          isLocalServer: _isLocal,
        ),
      );

  bool get _isLocal => const {
    'localhost',
    '127.0.0.1',
    '::1',
  }.contains(Uri.parse(_baseUrl).host);

  /// Requests that fail together share one check.
  Future<ServerCheck> _checkServer() =>
      _serverCheck ??= _askHealth().whenComplete(() {
        _serverCheck = null;
      });

  Future<ServerCheck>? _serverCheck;

  Future<ServerCheck> _askHealth() async {
    try {
      final response = await _http
          .get(
            Uri.parse('$_baseUrl/health'),
            headers: const {'Accept': 'application/json'},
          )
          .timeout(healthTimeout);
      return switch ((response.statusCode, _decode(response.bodyBytes))) {
        (200, {'status': 'ok'}) => ServerCheck.fine,
        (503, {'error': {'code': final String code}})
            when ApiErrorCode.parse(code) == ApiErrorCode.databaseUnavailable =>
          ServerCheck.databaseDown,
        // Such as a server in between, or the log in page of a hotel's Wi-Fi.
        _ => ServerCheck.unclear,
      };
    } on Exception {
      return ServerCheck.unreachable;
    }
  }

  static Object? _decode(List<int> bytes) {
    try {
      return jsonDecode(utf8.decode(bytes));
    } on FormatException {
      return null;
    }
  }
}
