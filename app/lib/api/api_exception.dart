enum ApiErrorKind {
  /// No answer: offline, server down, blocked by the browser, or too slow.
  unreachable,

  /// The server answered with an error status.
  rejected,

  /// The server answered with something that does not match docs/api.md.
  badResponse,
}

class ApiException implements Exception {
  const ApiException(this.kind, {this.status, this.code, this.message});

  final ApiErrorKind kind;
  final int? status;

  /// The `error.code` value from docs/api.md, such as `EMAIL_TAKEN`.
  final String? code;

  /// The server's `error.message`. Only shown to users for `INVALID_INPUT`.
  final String? message;

  bool get isUnauthorized => status == 401;
  bool get isNotFound => status == 404;

  /// True when the server may have done the work even though it looks failed.
  bool get isUncertain => kind != ApiErrorKind.rejected || (status ?? 0) >= 500;

  @override
  String toString() => 'ApiException(${kind.name}, $status, $code)';
}

/// A create that may or may not have been saved.
class UnconfirmedCreateException extends ApiException {
  const UnconfirmedCreateException({required this.checked})
    : super(ApiErrorKind.unreachable);

  /// True when the list was loaded again and the new item was not in it.
  final bool checked;
}

/// Something that had to be loaded first could not be, so nothing was sent.
class NotSentException extends ApiException {
  const NotSentException() : super(ApiErrorKind.unreachable);
}
