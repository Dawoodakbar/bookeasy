import { randomInt } from 'node:crypto';
import type { ErrorRequestHandler, Request, RequestHandler, Response } from 'express';
import { brokenRule, currentRequest, isDatabaseUnavailable, RULE_ERRORS, TOO_SLOW } from './database.js';
import { ApiError } from './errors.js';
import { describeCause, logLine, type Log } from './log.js';

const LETTERS_AND_DIGITS = 'abcdefghijklmnopqrstuvwxyz0123456789';

/** Gives each request the ID that connects an error on someone's screen to a line in the log. */
export const addRequestId: RequestHandler = (_req, res, next) => {
  res.locals.requestId = Array.from({ length: 8 }, () => LETTERS_AND_DIGITS[randomInt(36)]).join('');
  next();
};

/** Answers in time even when many slow queries add up. After that answer, nothing is saved any more. */
export const limitTime = (limitMs: number, log: Log): RequestHandler => (req, res, next) => {
  const request = { ended: false };
  const timer = setTimeout(() => {
    request.ended = true;
    sendError(new ApiError('DATABASE_UNAVAILABLE', { cause: new Error(TOO_SLOW) }), req, res, log);
  }, limitMs);
  res.once('close', () => clearTimeout(timer));
  currentRequest.run(request, next);
};

export const pathNotFound: RequestHandler = () => {
  throw new ApiError('PATH_NOT_FOUND');
};

export const handleErrors = (log: Log): ErrorRequestHandler => (err, req, res, _next) => sendError(err, req, res, log);

/** The only place that sends errors: one answer and one line in the log for each. */
function sendError(err: unknown, req: Request, res: Response, log: Log): void {
  // Work that ends after limitTime has already answered lands here; there is nothing more to say.
  if (res.headersSent) return;
  const { status, code, message, fields, cause } = toApiError(err);
  const requestId: string = res.locals.requestId;
  const path = req.originalUrl.split('?')[0];
  log(logLine({ requestId, method: req.method, path, status, code, ...(status >= 500 && { cause: describeCause(cause) }) }));
  res.status(status).json({ error: { code, message, requestId, fields } });
}

function toApiError(err: unknown): ApiError {
  if (err instanceof ApiError) return err;
  const rule = RULE_ERRORS[brokenRule(err) ?? ''];
  if (rule) return new ApiError(rule);
  if (err instanceof URIError) return new ApiError('PATH_NOT_FOUND'); // A broken %-code, such as /staff/%zz.
  // Only the JSON reader throws errors that carry a 4xx status. This comes before the database,
  // because a client that disconnects halfway gives a network code (ECONNABORTED) as well.
  const { status } = (err ?? {}) as { status?: unknown };
  if (status === 413) return new ApiError('BODY_TOO_LARGE');
  if (typeof status === 'number' && status >= 400 && status < 500) return new ApiError('INVALID_JSON');
  if (isDatabaseUnavailable(err)) return new ApiError('DATABASE_UNAVAILABLE', { cause: err });
  return new ApiError('INTERNAL_ERROR', { cause: err });
}
