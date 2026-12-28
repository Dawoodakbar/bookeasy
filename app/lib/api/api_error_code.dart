/// Every `error.code` in the table of docs/api.md.
enum ApiErrorCode {
  invalidInput('INVALID_INPUT'),
  invalidJson('INVALID_JSON'),
  wrongLogin('WRONG_LOGIN'),
  loginRequired('LOGIN_REQUIRED'),
  sessionExpired('SESSION_EXPIRED'),
  ownersOnly('OWNERS_ONLY'),
  customersOnly('CUSTOMERS_ONLY'),
  pathNotFound('PATH_NOT_FOUND'),
  businessNotSetUp('BUSINESS_NOT_SET_UP'),
  serviceNotFound('SERVICE_NOT_FOUND'),
  staffNotFound('STAFF_NOT_FOUND'),
  timeOffNotFound('TIME_OFF_NOT_FOUND'),
  practiceNotFound('PRACTICE_NOT_FOUND'),
  appointmentNotFound('APPOINTMENT_NOT_FOUND'),
  emailTaken('EMAIL_TAKEN'),
  businessExists('BUSINESS_EXISTS'),
  limitReached('LIMIT_REACHED'),
  hasAppointments('HAS_APPOINTMENTS'),
  slotTaken('SLOT_TAKEN'),
  serviceChanged('SERVICE_CHANGED'),
  tooLate('TOO_LATE'),
  tooEarly('TOO_EARLY'),
  appointmentClosed('APPOINTMENT_CLOSED'),
  bodyTooLarge('BODY_TOO_LARGE'),
  rateLimited('RATE_LIMITED'),
  internalError('INTERNAL_ERROR'),
  databaseUnavailable('DATABASE_UNAVAILABLE'),

  /// A code from a newer server. The status then decides what to do.
  unknown(null);

  const ApiErrorCode(this.wireName);

  final String? wireName;

  static ApiErrorCode parse(String wireName) => values.firstWhere(
    (code) => code.wireName == wireName,
    orElse: () => unknown,
  );
}
