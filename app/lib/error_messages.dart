import 'api/api_exception.dart';

const _unreachable =
    'We could not reach BookEasy. Check your connection and try again.';
const _somethingWrong =
    'Something went wrong on our side. Please try again in a moment.';

const _signUpUnanswered =
    "We didn't get an answer from BookEasy. Your account may have been "
    'created, so try logging in first.';
const _invalidInput =
    'Some details were not accepted. Please check them and try again.';
const _maxServerMessageLength = 200;
const _rateLimited = 'Too many tries. Please wait and try again.';

const checkFieldsMessage = 'Please fix the mistakes shown above.';
const storageReadMessage = 'We could not read your saved login on this device.';
const loginNotSavedMessage =
    'We could not save your login on this device, so you will need to log in '
    'again next time.';
const sessionExpiredMessage = 'Your login has expired. Please log in again.';
const logOutFailedMessage = 'We could not log you out. Please try again.';

String logInErrorMessage(ApiException error) =>
    error.isUnauthorized ? 'Wrong email or password.' : _common(error);

String signUpErrorMessage(ApiException error) {
  // The request may have arrived even though the answer did not.
  if (error.kind == ApiErrorKind.unreachable) return _signUpUnanswered;
  if (error.code == 'EMAIL_TAKEN') {
    return 'An account with this email already exists. Log in, or use another '
        'email.';
  }
  return _common(error);
}

String restoreErrorMessage(ApiException error) => _common(error);

String _common(ApiException error) {
  if (error.kind == ApiErrorKind.unreachable) return _unreachable;
  if (error.status == 429) return _rateLimited;
  if (error.code == 'INVALID_INPUT') {
    final message = error.message?.trim() ?? '';
    return message.isEmpty || message.length > _maxServerMessageLength
        ? _invalidInput
        : message;
  }
  return error.status == 400 ? _invalidInput : _somethingWrong;
}

String loadErrorMessage(ApiException error) =>
    error.isNotFound ? _gone : _forOwner(error);

String removeErrorMessage(ApiException error) => _forOwner(error);

String saveErrorMessage(ApiException error) => switch (error) {
  UnconfirmedCreateException(checked: true) =>
    'We did not get an answer, and it is not in the list yet. Save will check '
        'the list again first, so it is not added twice.',
  UnconfirmedCreateException() =>
    'We did not get an answer, so this may already be saved. Save will check '
        'the list first, so it is not added twice.',
  NotSentException() =>
    'We could not load the latest list, so nothing was saved. Please try '
        'again.',
  _ when error.isNotFound => _gone,
  _ when error.code == 'BUSINESS_EXISTS' =>
    'You already have a practice. Try again to open it.',
  _ when error.isUncertain =>
    'We did not get an answer, so your changes may not be saved. It is safe '
        'to try again.',
  _ => _forOwner(error),
};

const _gone =
    'This is no longer there. It may have been removed on another device.';

String _forOwner(ApiException error) => switch (error.status) {
  401 => sessionExpiredMessage,
  403 => 'This account is not allowed to do that.',
  _ => _common(error),
};
