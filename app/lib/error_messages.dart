import 'api/api_error_code.dart';
import 'api/api_exception.dart';
import 'models/user.dart';

/// Every error message in the app is written here.

/// A page where the user can solve the problem.
enum NextStep {
  logIn('Log in'),
  appointments('My appointments'),
  practice('Back to the practice'),
  times('Choose another time'),
  appointment('Back to the appointment'),
  calendar('Back to the calendar');

  const NextStep(this.label);
  final String label;
}

/// What to tell the user about one error.
class ErrorInfo {
  const ErrorInfo(
    this.message, {
    this.detail,
    this.errorNumber,
    this.developerHint,
    this.wait,
    this.canRetry = false,
    this.isFinal = false,
    this.next,
    this.field,
  });

  final String message;

  /// A second, shorter thing to know.
  final String? detail;

  /// Lets support find the error in the server's log.
  final String? errorNumber;
  final String? developerHint;

  /// Set when trying again is refused until then.
  final RetryWaitTime? wait;

  /// Whether the same request may work next time.
  final bool canRetry;

  /// Whether sending it again can never work, so there should be no button.
  final bool isFinal;
  final NextStep? next;

  /// The field this is about, if any. A new value there makes it old.
  final String? field;
}

const checkFieldsMessage = 'Please fix the marked fields.';
const notSavedMessage = 'What you typed has not been saved.';
const maybeSavedMessage =
    'Your last save may have worked. Check the list before you add it again, '
    'or the details before you change them again.';
const maybeBookedMessage =
    'Your appointment may already be booked. Look in My appointments before you '
    'book another time.';
const maybeAddedMessage =
    'This booking may already be saved. Look in the calendar before you add it '
    'again.';
const canTryAgainMessage = 'You can try again now.';
const storageReadMessage = 'We could not read your saved login on this device.';
const loginNotSavedMessage =
    'We could not save your login on this device, so you will need to log in '
    'again next time.';
const codeHelpMessage =
    'It can take a minute. Look in the spam folder too. The code works for '
    '1 hour.';
const loggedOutEverywhereMessage = 'You are logged out on all devices.';
const accountDeletedMessage = 'Your account is deleted.';
const logOutFailedMessage = 'We could not log you out. Please try again.';
const brokenPartMessage =
    'This part of the app stopped working. Please go back, or close the app '
    'and open it again.';
const serviceLimitMessage =
    'Your practice already has 100 services, which is the most it can have. '
    'Nothing was added. Removing a service frees a place.';
const staffLimitMessage =
    'Your practice already has 50 staff members, which is the most it can '
    'have. Nothing was added. Removing a staff member frees a place.';

const appointmentLimitMessage =
    'You already have 10 upcoming appointments, which is the most you can '
    'have. Nothing was booked. You can book again when one is over or '
    'cancelled.';

const _localServerHint =
    'For developers: start the backend with scripts/start.sh.';
const _appError =
    'Something went wrong in the app. Please try again. If it happens again, '
    'close the app and open it again.';
const _needsUpdate =
    'The app and BookEasy do not understand each other. The app may need an '
    'update.';
const _notAccepted =
    'Some details were not accepted. Please check them and try again.';
const _longestServerText = 200;

/// The words for every code in docs/api.md. Leaving one out does not compile.
String codeMessage(ApiErrorCode code) => switch (code) {
  ApiErrorCode.invalidInput => _notAccepted,
  ApiErrorCode.invalidJson ||
  ApiErrorCode.bodyTooLarge ||
  ApiErrorCode.pathNotFound => _needsUpdate,
  ApiErrorCode.wrongLogin => 'Wrong email or password.',
  ApiErrorCode.loginRequired => 'Please log in.',
  ApiErrorCode.sessionExpired => 'Your login has expired. Please log in again.',
  ApiErrorCode.ownersOnly => 'Only practice owners can do this.',
  ApiErrorCode.customersOnly =>
    'Only customers can do this. To book for yourself, log in with a customer '
        'account.',
  ApiErrorCode.businessNotSetUp => 'Set up your practice first.',
  ApiErrorCode.serviceNotFound =>
    'We could not find this service. It may have been removed.',
  ApiErrorCode.staffNotFound =>
    'We could not find this staff member. They may have been removed.',
  ApiErrorCode.timeOffNotFound =>
    'We could not find these days off. They may have been removed.',
  ApiErrorCode.practiceNotFound =>
    'We could not find this practice. It may not be open for booking any more.',
  ApiErrorCode.appointmentNotFound => 'We could not find this appointment.',
  ApiErrorCode.emailTaken =>
    'An account with this email already exists. Log in, or use another email.',
  ApiErrorCode.businessExists =>
    'You already have a practice. Try again to open it.',
  ApiErrorCode.limitReached =>
    'You already have the most that is allowed. Nothing was added.',
  ApiErrorCode.slotTaken =>
    'That slot was just taken. Please choose another time.',
  ApiErrorCode.hasAppointments =>
    'This cannot be removed, because it still has upcoming appointments.',
  ApiErrorCode.serviceChanged =>
    'The price or length of this service has just changed.',
  ApiErrorCode.tooLate =>
    'This appointment starts in less than 24 hours, so it cannot be changed or '
        'cancelled in the app. Please contact the practice.',
  ApiErrorCode.tooEarly =>
    'This appointment has not started yet, so it cannot be completed or a '
        'no-show.',
  ApiErrorCode.appointmentClosed =>
    'This appointment is already cancelled or over, so it cannot be changed.',
  ApiErrorCode.rateLimited =>
    'Too many tries. Please wait a few minutes and try again.',
  ApiErrorCode.internalError =>
    'Something went wrong on our side. Please try again in a moment.',
  ApiErrorCode.databaseUnavailable =>
    'BookEasy cannot use its data right now. Please try again in a few '
        'minutes.',
  ApiErrorCode.unknown => 'That did not work. Please try again.',
};

/// For a code this version of the app does not know, or an error that did not
/// come from our API.
String _statusMessage(ApiException error) => switch (error.status ?? 0) {
  401 =>
    'This request was not accepted. Please try again. If it keeps happening, '
        'log in again.',
  403 => 'This account is not allowed to do that.',
  429 => _rateLimited(error.wait),
  503 =>
    'BookEasy is not available right now. Please try again in a few '
        'minutes.',
  >= 500 => codeMessage(ApiErrorCode.internalError),
  _ when error.code == null => _needsUpdate,
  400 => _notAccepted,
  404 => 'This is not there any more. It may have been removed.',
  409 => 'Something changed in the meantime. Please check and try again.',
  _ => codeMessage(ApiErrorCode.unknown),
};

String _rateLimited(RetryWaitTime? wait) => wait == null
    ? codeMessage(ApiErrorCode.rateLimited)
    : 'Too many tries. Please wait ${waitText(wait.length.inSeconds)}.';

/// Such as `45 seconds` or `3 minutes`, never too short.
String waitText(int seconds) {
  final (count, unit) = seconds < 60
      ? (seconds, 'second')
      : ((seconds / 60).ceil(), 'minute');
  return '$count $unit${count == 1 ? '' : 's'}';
}

/// Says only what is known: a browser cannot tell a server that is off from a
/// device that is offline.
String _noAnswerMessage(NoAnswer? noAnswer) => switch (noAnswer) {
  (server: ServerCheck.unreachable, timedOut: false, isLocalServer: _) =>
    'We could not reach BookEasy. It may be switched off, or this device may '
        'have no internet.',
  (server: ServerCheck.unreachable, timedOut: true, isLocalServer: _) =>
    'We could not reach BookEasy in time. It may be switched off or very slow, '
        'or this device may have a weak connection.',
  (server: ServerCheck.databaseDown, timedOut: _, isLocalServer: _) =>
    'BookEasy is switched on, but it cannot use its data right now. Please try '
        'again in a few minutes.',
  (server: ServerCheck.fine, timedOut: false, isLocalServer: _) =>
    'BookEasy is working, but this request got no answer. Please try again.',
  (server: ServerCheck.fine, timedOut: true, isLocalServer: _) =>
    'BookEasy is working, but this request took too long. Please try again.',
  _ =>
    'We did not get an answer from BookEasy, and we could not find out why. '
        'Please try again.',
};

/// The server's own words, which are only used for wrong input.
String _inputMessage(ApiException error) {
  final texts = {
    if (error.fields.isEmpty)
      ?error.message?.trim()
    else
      ...error.fields.values,
  }.where((text) => text.isNotEmpty).map(fieldMessage);
  return texts.isEmpty ? _notAccepted : texts.toSet().join('\n');
}

/// The text for under one field.
String fieldMessage(String serverText) =>
    serverText.length > _longestServerText ? _notAccepted : serverText;

String _message(ApiException error) => switch (error) {
  // The list was loaded after this request got lost, so the server is there.
  UnconfirmedException(checked: true, :final noAnswer?) => _noAnswerMessage((
    timedOut: noAnswer.timedOut,
    server: ServerCheck.fine,
    isLocalServer: false,
  )),
  ApiException(kind: ApiErrorKind.unreachable) => _noAnswerMessage(
    error.noAnswer,
  ),
  ApiException(kind: ApiErrorKind.badResponse) => _needsUpdate,
  ApiException(kind: ApiErrorKind.app) => _appError,
  ApiException(code: ApiErrorCode.invalidInput) => _inputMessage(error),
  ApiException(code: ApiErrorCode.rateLimited) => _rateLimited(error.wait),
  ApiException(code: null || ApiErrorCode.unknown) => _statusMessage(error),
  ApiException(:final code?) => codeMessage(code),
};

ErrorInfo _describe(
  ApiException error, {
  String? message,
  String? detail,
  NextStep? next,
}) {
  final isServerError = (error.status ?? 0) >= 500;
  final text = message ?? _message(error);
  return ErrorInfo(
    text,
    detail: detail,
    next: next,
    isFinal:
        error.isGone ||
        error.code == ApiErrorCode.customersOnly ||
        error.code == ApiErrorCode.hasAppointments,
    errorNumber: isServerError || text == _needsUpdate ? error.requestId : null,
    developerHint: switch (error.noAnswer) {
      // The list was loaded since, so the server is on.
      _ when error is UnconfirmedException && error.checked => null,
      (server: ServerCheck.unreachable, isLocalServer: true, timedOut: _) =>
        _localServerHint,
      _ => null,
    },
    wait: error.status == 429 ? error.wait : null,
    canRetry:
        isServerError ||
        error.kind == ApiErrorKind.unreachable ||
        error.kind == ApiErrorKind.app,
  );
}

ErrorInfo logInError(ApiException error) => _describe(
  error,
  message: error.code == ApiErrorCode.unknown && error.status == 401
      ? codeMessage(ApiErrorCode.wrongLogin)
      : null,
);

/// [triedBefore] is true when an earlier try with this email got no clear
/// answer.
ErrorInfo signUpError(ApiException error, {required bool triedBefore}) {
  if (error.code == ApiErrorCode.emailTaken) {
    return ErrorInfo(
      triedBefore
          ? 'This email already has an account. It may be from your earlier '
                'try, or from before. Log in, or use another email.'
          : codeMessage(ApiErrorCode.emailTaken),
      next: NextStep.logIn,
      field: 'email',
    );
  }
  final noAnswer = error.noAnswer;
  // With no connection at all, the request most likely never arrived. If it
  // did, the next try says so.
  final neverArrived =
      noAnswer?.server == ServerCheck.unreachable && !noAnswer!.timedOut;
  return _describe(
    error,
    message: error.kind == ApiErrorKind.unreachable
        ? '${_message(error)} What you typed is still here.'
        : null,
    detail: error.isUncertain && !neverArrived
        ? 'Your account may already exist. If so, you can log in.'
        : null,
  );
}

ErrorInfo confirmEmailError(ApiException error) => _describe(
  error,
  detail: error.isUncertain ? 'It is safe to try again.' : null,
);

ErrorInfo emailCodeError(ApiException error) => _describe(
  error,
  message: switch (error) {
    ApiException(code: ApiErrorCode.rateLimited, :final wait?) =>
      'We have sent you a code already. You can ask for another in '
          '${waitText(wait.length.inSeconds)}.',
    _ => null,
  },
);

ErrorInfo forgotPasswordError(ApiException error) => _describe(error);

ErrorInfo resetPasswordError(ApiException error) => _describe(
  error,
  detail: error.isUncertain
      ? 'Your new password may already be saved. If so, you can log in with it.'
      : null,
  next: error.isUncertain ? NextStep.logIn : null,
);

ErrorInfo logOutEverywhereError(ApiException error) => _describe(
  error,
  detail: error.isUncertain
      ? 'You may still be logged in on other devices. It is safe to try again.'
      : null,
);

ErrorInfo deleteAccountError(ApiException error, UserRole role) => _describe(
  error,
  message: error.code == ApiErrorCode.hasAppointments
      ? switch (role) {
          UserRole.customer =>
            'You still have upcoming appointments, so nothing was deleted. '
                'Cancel them in My appointments, or wait until they are over.',
          UserRole.owner =>
            'Your practice still has upcoming appointments, so nothing was '
                'deleted. Cancel them in the calendar, or wait until they are '
                'over.',
        }
      : null,
  detail: error.isUncertain
      ? 'Your account may already be deleted. It is safe to try again.'
      : null,
);

/// Null means the login saved on this device could not be read.
ErrorInfo restoreError(ApiException? error) => error == null
    ? const ErrorInfo(storageReadMessage, canRetry: true)
    : _describe(error);

/// Why the user was signed out.
ErrorInfo signedOutError(ApiException error) => _describe(error);

ErrorInfo codeError(ApiException error) => _describe(
  error,
  message: error.isGone
      ? 'No practice that is open for booking has this code. Check it with '
            'your dentist, or search by name.'
      : null,
);

ErrorInfo loadError(ApiException error) => _describe(error);

/// [hasAppointments] explains `HAS_APPOINTMENTS`, and what to do about it.
ErrorInfo removeError(ApiException error, {String? hasAppointments}) =>
    _describe(
      error,
      message: error.code == ApiErrorCode.hasAppointments
          ? hasAppointments
          : null,
      detail: error.isUncertain
          ? 'It may already be removed. It is safe to try again.'
          : null,
    );

/// [limitMessage] explains `LIMIT_REACHED`, for things that have a limit.
ErrorInfo saveError(ApiException error, {String? limitMessage}) => _describe(
  error,
  message: error.code == ApiErrorCode.limitReached ? limitMessage : null,
  detail: switch (error) {
    UnconfirmedException(checked: true) =>
      'It is not in the list yet. Save will check the list again first, so it '
          'is not added twice.',
    UnconfirmedException() =>
      'It may already be saved. Save will check the list first, so it is not '
          'added twice.',
    NotSentException() =>
      'We could not load the latest list, so nothing was saved.',
    _ when error.isUncertain =>
      'Your changes may not be saved. It is safe to try again.',
    _ => null,
  },
);

String staffHasAppointments(String name) =>
    '$name still has upcoming appointments, so nothing was removed. You can '
    'move or cancel them in the calendar, or wait until they are over. To stop '
    'new bookings until then, remove their working hours.';

String serviceHasAppointments(String name) =>
    '$name still has upcoming appointments, so nothing was removed. You can '
    'cancel them in the calendar, or wait until they are over. To stop new '
    'bookings until then, take it away from every staff member who offers it.';

/// [newOffer] is the length and price now, for `SERVICE_CHANGED`. [byOwner] is
/// true when the owner books for a guest.
ErrorInfo bookError(
  ApiException error, {
  required String newOffer,
  bool byOwner = false,
}) => switch (error) {
  NotSentException() => _describe(
    error,
    message:
        '${codeMessage(ApiErrorCode.serviceChanged)} Nothing was booked, '
        'and we could not load what it is now.',
    detail: _message(error),
  ),
  _ when error.isUncertain => _describe(
    error,
    message:
        '${byOwner ? 'This' : 'Your'} appointment may be booked, but we did '
        'not get a clear answer.',
    detail:
        '${_message(error)} Trying again is safe: it never books twice. '
        'You can also look in '
        '${byOwner ? 'the calendar' : 'My appointments'}.',
    next: byOwner ? NextStep.calendar : NextStep.appointments,
  ),
  _ => _describe(
    error,
    message: switch (error.code) {
      ApiErrorCode.serviceChanged =>
        '${codeMessage(ApiErrorCode.serviceChanged)} It is now $newOffer. '
            'Nothing was booked. Please check it, and then book again.',
      ApiErrorCode.limitReached => appointmentLimitMessage,
      _ => null,
    },
    detail: error.isGone ? 'Nothing was booked.' : null,
    next: switch (error.code) {
      ApiErrorCode.limitReached => NextStep.appointments,
      _ when error.isGone => byOwner ? NextStep.calendar : NextStep.practice,
      _ => null,
    },
  ),
};

ErrorInfo cancelError(ApiException error, {bool byOwner = false}) =>
    _changeError(error, done: 'cancelled', byOwner: byOwner);

ErrorInfo markError(ApiException error) =>
    _changeError(error, done: 'changed', byOwner: true);

ErrorInfo moveError(ApiException error, {bool byOwner = false}) {
  final info = _changeError(error, done: 'moved', byOwner: byOwner);
  return switch (error.code) {
    ApiErrorCode.staffNotFound => _describe(
      error,
      message:
          'This staff member does not offer this any more. The old time is '
          'still booked.',
      next: NextStep.times,
    ),
    ApiErrorCode.serviceNotFound => _describe(
      error,
      message: byOwner ? serviceGoneForOwnerMessage : serviceGoneMessage,
      next: NextStep.appointment,
    ),
    _ => info,
  };
}

const serviceGoneMessage =
    'The practice does not offer this service any more, so there are no other '
    'times. Your appointment stays booked. Please contact the practice if you '
    'cannot come.';

const serviceGoneForOwnerMessage =
    'Nobody offers this service any more, so there are no other times. The '
    'appointment stays booked.';

/// All changes can be sent again without harm.
ErrorInfo _changeError(
  ApiException error, {
  required String done,
  required bool byOwner,
}) => _describe(
  error,
  message: switch (error) {
    UnconfirmedException(checked: true) =>
      '${byOwner ? 'The' : 'Your'} appointment was not $done when we checked just now.',
    _ when error.isUncertain =>
      '${byOwner ? 'The' : 'Your'} appointment may be $done, but we did not '
          'get a clear answer.',
    _ => null,
  },
  detail: error.isUncertain ? '${_message(error)} Trying again is safe.' : null,
  next: error.isUncertain || error.isGone ? NextStep.appointment : null,
);
