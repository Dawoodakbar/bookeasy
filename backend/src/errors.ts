import type { ErrorRequestHandler, RequestHandler } from 'express';

/** An error whose code and message are sent to the client. */
export class ApiError extends Error {
  constructor(
    readonly status: number,
    readonly code: string,
    message: string,
  ) {
    super(message);
  }
}

export const invalidInput = (message: string) => new ApiError(400, 'INVALID_INPUT', message);
export const unauthorized = (message: string) => new ApiError(401, 'UNAUTHORIZED', message);
export const forbidden = (message: string) => new ApiError(403, 'FORBIDDEN', message);
export const notFound = () => new ApiError(404, 'NOT_FOUND', 'Not found');

export const notFoundHandler: RequestHandler = () => {
  throw notFound();
};

export const errorHandler: ErrorRequestHandler = (err, _req, res, next) => {
  if (res.headersSent) return next(err);
  const error = toApiError(err);
  res.status(error.status).json({ error: { code: error.code, message: error.message } });
};

function toApiError(err: unknown): ApiError {
  if (err instanceof ApiError) return err;
  if (err instanceof URIError) return notFound(); // A broken %-code in the path, such as /staff/%zz.
  // Express and its JSON parser mark bad requests (broken JSON, body too large) with a 4xx status.
  const { status, type } = (err ?? {}) as { status?: unknown; type?: unknown };
  if (typeof status === 'number' && status >= 400 && status < 500) {
    return invalidInput(
      type === 'entity.parse.failed' ? 'The request body is not valid JSON' : 'The request could not be read',
    );
  }
  console.error(err);
  return new ApiError(500, 'INTERNAL_ERROR', 'Something went wrong');
}
