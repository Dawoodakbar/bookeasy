/**
 * Every error the API can give: its status, and what to say when nothing more specific is known.
 * This matches the table in docs/api.md; a test compares the two.
 */
export const ERRORS = {
  INVALID_INPUT: { status: 400, message: 'Something in the request is missing or wrong' },
  INVALID_JSON: { status: 400, message: 'The request body is not readable JSON' },
  WRONG_LOGIN: { status: 401, message: 'Wrong email or password' },
  LOGIN_REQUIRED: { status: 401, message: 'Please log in' },
  SESSION_EXPIRED: { status: 401, message: 'You have been logged out after a while. Please log in again' },
  OWNERS_ONLY: { status: 403, message: 'Only business owners can do this' },
  CUSTOMERS_ONLY: { status: 403, message: 'Only customers can do this' },
  PATH_NOT_FOUND: { status: 404, message: 'There is nothing at this address' },
  BUSINESS_NOT_SET_UP: { status: 404, message: 'Set up your practice first' },
  SERVICE_NOT_FOUND: { status: 404, message: 'This service was not found' },
  STAFF_NOT_FOUND: { status: 404, message: 'This staff member was not found' },
  TIME_OFF_NOT_FOUND: { status: 404, message: 'These days off were not found' },
  PRACTICE_NOT_FOUND: { status: 404, message: 'This practice was not found' },
  APPOINTMENT_NOT_FOUND: { status: 404, message: 'This appointment was not found' },
  EMAIL_TAKEN: { status: 409, message: 'An account with this email already exists' },
  BUSINESS_EXISTS: { status: 409, message: 'You already have a business' },
  LIMIT_REACHED: { status: 409, message: 'You cannot add any more' },
  HAS_APPOINTMENTS: { status: 409, message: 'This still has upcoming appointments, so it cannot be removed' },
  SLOT_TAKEN: { status: 409, message: 'That slot was just taken' },
  SERVICE_CHANGED: { status: 409, message: 'The price or length of this service has just changed' },
  TOO_LATE: { status: 409, message: 'It is too late to change this appointment' },
  TOO_EARLY: { status: 409, message: 'This appointment has not started yet' },
  APPOINTMENT_CLOSED: { status: 409, message: 'This appointment is already cancelled or over' },
  BODY_TOO_LARGE: { status: 413, message: 'The request is too large' },
  RATE_LIMITED: { status: 429, message: 'Too many tries. Please wait and try again' },
  INTERNAL_ERROR: { status: 500, message: 'Something went wrong on our side' },
  // When a connection breaks during a save, nobody can know whether it was saved. So never say it was not.
  DATABASE_UNAVAILABLE: {
    status: 503,
    message: 'BookEasy cannot reach its data right now. Try again in a moment. If you were saving a change, check it first',
  },
} as const satisfies Record<string, { status: number; message: string }>;

export type ErrorCode = keyof typeof ERRORS;

/** What is wrong with each field, by its name in the body or query. */
export type Fields = Record<string, string>;

/** Throw this for every expected problem. `cause` is only for the server's log. */
export class ApiError extends Error {
  readonly status: number;
  readonly fields?: Fields;

  constructor(
    readonly code: ErrorCode,
    { message = ERRORS[code].message, fields, cause }: { message?: string; fields?: Fields; cause?: unknown } = {},
  ) {
    super(message, { cause });
    this.status = ERRORS[code].status;
    this.fields = fields;
  }
}
