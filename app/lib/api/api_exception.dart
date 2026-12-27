import 'api_error_code.dart';

enum ApiErrorKind {
  /// No answer: offline, server down, blocked by the browser, or too slow.
  unreachable,

  /// The server answered with an error status.
  rejected,

  /// The server answered with something that does not match docs/api.md.
  badResponse,

  /// A mistake in the app itself.
  app,
}

/// What `GET /health` said just after a request got no answer.
enum ServerCheck {
  /// No answer either: the server is off, or this device is offline. A browser
  /// cannot tell which.
  unreachable,

  /// The server is on, but its database is not.
  databaseDown,

  /// The server is fine, so only this one request was lost.
  fine,

  /// Something answered, but not as docs/api.md says.
  unclear,
}

/// What is known about a request that got no answer.
typedef NoAnswer = ({
  /// Whether waiting took too long. Otherwise the connection failed.
  bool timedOut,
  ServerCheck server,

  /// Whether the API address is this computer, as during development.
  bool isLocalServer,
});

/// How long the server asked to wait, and when that is over.
typedef RetryWaitTime = ({Duration length, DateTime until});

class ApiException implements Exception {
  const ApiException(
    this.kind, {
    this.status,
    this.code,
    this.message,
    this.fields = const {},
    this.requestId,
    this.wait,
    this.noAnswer,
  });

  /// Everything that is known about [cause], for an error that adds to it.
  ApiException._because(ApiException? cause)
    : this(
        cause?.kind ?? ApiErrorKind.unreachable,
        status: cause?.status,
        code: cause?.code,
        message: cause?.message,
        fields: cause?.fields ?? const {},
        requestId: cause?.requestId,
        wait: cause?.wait,
        noAnswer: cause?.noAnswer,
      );

  final ApiErrorKind kind;
  final int? status;

  /// Null when the answer had no code at all, so it is not from our API.
  final ApiErrorCode? code;

  /// The server's `error.message`. Only shown to users for `INVALID_INPUT`.
  final String? message;

  /// The first problem of every wrong field, by its name in the request.
  final Map<String, String> fields;

  /// Links this error to one line in the server's log.
  final String? requestId;

  final RetryWaitTime? wait;
  final NoAnswer? noAnswer;

  /// The server no longer accepts the token. Only our own codes say that: any
  /// other 401 may come from something in between, such as a hotel's Wi-Fi.
  bool get endsSession =>
      code == ApiErrorCode.loginRequired || code == ApiErrorCode.sessionExpired;

  /// The health check has just failed too, so asking for more is pointless.
  bool get serverIsUnreachable => noAnswer?.server == ServerCheck.unreachable;

  /// What was asked for does not exist any more, or is closed for good, so the
  /// old value is wrong and trying again will not help.
  bool get isGone => switch (code) {
    ApiErrorCode.serviceNotFound ||
    ApiErrorCode.staffNotFound ||
    ApiErrorCode.timeOffNotFound ||
    ApiErrorCode.practiceNotFound ||
    ApiErrorCode.appointmentNotFound ||
    ApiErrorCode.appointmentClosed ||
    ApiErrorCode.tooLate => true,
    ApiErrorCode.unknown => status == 404,
    _ => false,
  };

  /// True when the server may have done the work even though it looks failed.
  bool get isUncertain => kind != ApiErrorKind.rejected || (status ?? 0) >= 500;

  @override
  String toString() =>
      '$runtimeType(${kind.name}, $status, ${code?.name}, $requestId)';
}

/// A create, or a change to an appointment, that may or may not have been
/// saved.
class UnconfirmedException extends ApiException {
  UnconfirmedException(super.cause, {required this.checked}) : super._because();

  /// True when it was loaded again afterwards, and the change was not there.
  final bool checked;

  @override
  bool get isUncertain => true;
}

/// Something that had to be loaded first could not be, so nothing was sent.
class NotSentException extends ApiException {
  NotSentException(super.cause) : super._because();

  @override
  bool get isUncertain => false;
}
